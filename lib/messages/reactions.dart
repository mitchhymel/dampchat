import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/big_emoji.dart';
import '../emotes/image_packs.dart';
import '../formatting/formatted_body.dart';
import '../settings/emote_size_prefs.dart';
import '../theme/dampchat_theme.dart';
import 'emoji_picker.dart';
import 'recent_emoji.dart';
import '../widgets/hover_ink.dart';

/// Everyone who reacted to a message with the same key.
class ReactionGroup {
  final String key;
  final List<Event> events;

  /// The current user's reaction in this group, if they reacted.
  final Event? mine;

  const ReactionGroup(this.key, this.events, this.mine);
}

String? reactionKey(Event reaction) => reaction.content
    .tryGetMap<String, Object?>('m.relates_to')
    ?.tryGet<String>('key');

/// [event]'s `m.annotation` reactions grouped by key, in the order each key
/// was first used.
List<ReactionGroup> reactionGroups(Event event, Timeline timeline) {
  final me = event.room.client.userID;
  final reactions =
      event
          .aggregatedEvents(timeline, RelationshipTypes.reaction)
          .where((e) => !e.redacted && e.type == EventTypes.Reaction)
          .toList()
        ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
  final groups = <String, List<Event>>{};
  for (final r in reactions) {
    final key = reactionKey(r);
    if (key == null || key.isEmpty) continue;
    final list = groups.putIfAbsent(key, () => []);
    // One reaction per user and key counts (the spec asks servers to
    // reject duplicates, but not every server does).
    if (list.any((e) => e.senderId == r.senderId)) continue;
    list.add(r);
  }
  return [
    for (final MapEntry(:key, :value) in groups.entries)
      ReactionGroup(
        key,
        value,
        value.where((e) => e.senderId == me).firstOrNull,
      ),
  ];
}

/// The shortcode a custom-emoji reaction carries (without colons), from
/// the `shortcode` field Cinny and FluffyChat send or Beeper's
/// `com.beeper.reaction.shortcode`.
String? reactionShortcode(Event reaction) {
  final raw =
      reaction.content.tryGet<String>('shortcode') ??
      reaction.content.tryGet<String>('com.beeper.reaction.shortcode');
  if (raw == null || raw.isEmpty) return null;
  return raw.replaceAll(RegExp(r'^:|:$'), '');
}

/// Sends a reaction. Custom emoji (mxc:// keys) also carry their
/// shortcode, so clients that can't show the image can show its name.
Future<String?> sendReaction(
  Room room,
  String eventId,
  String key, {
  String? shortcode,
}) {
  return room.sendEvent({
    'm.relates_to': {
      'rel_type': RelationshipTypes.reaction,
      'event_id': eventId,
      'key': key,
    },
    if (shortcode != null && key.startsWith('mxc://')) ...{
      'shortcode': shortcode,
      'com.beeper.reaction.shortcode': ':$shortcode:',
    },
  }, type: EventTypes.Reaction);
}

/// Adds the user's [key] reaction to [event], or takes it back if they
/// already reacted with it. With [addOnly], an existing reaction stays.
Future<void> toggleReaction(
  BuildContext context,
  Event event,
  Timeline timeline,
  String key, {
  String? shortcode,
  bool addOnly = false,
}) => _toggleReaction(
  ScaffoldMessenger.of(context),
  event,
  timeline,
  key,
  shortcode: shortcode,
  addOnly: addOnly,
);

Future<void> _toggleReaction(
  ScaffoldMessengerState messenger,
  Event event,
  Timeline timeline,
  String key, {
  String? shortcode,
  bool addOnly = false,
}) async {
  final group = reactionGroups(
    event,
    timeline,
  ).where((g) => g.key == key).firstOrNull;
  final mine = group?.mine;
  try {
    if (mine != null) {
      if (!addOnly) await mine.redactEvent();
    } else {
      // Joining someone else's custom emoji reaction: reuse its name.
      shortcode ??= group?.events.map(reactionShortcode).nonNulls.firstOrNull;
      await sendReaction(event.room, event.eventId, key, shortcode: shortcode);
      await recordEmojiUse(event.room.client, key);
    }
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't update the reaction: $e")),
    );
  }
}

/// Opens the picker (Unicode emoji plus the room's custom emoji) and
/// reacts to [event] with the choice.
Future<void> pickReaction(
  BuildContext context,
  Event event,
  Timeline timeline,
) async {
  // The caller (the hover toolbar) may be gone by the time the picker
  // closes, so hold on to the messenger instead of the context.
  final messenger = ScaffoldMessenger.of(context);
  final item = await showEmojiPicker(
    context,
    client: event.room.client,
    packs: availablePacks(event.room),
  );
  if (item == null) return;
  await _toggleReaction(
    messenger,
    event,
    timeline,
    item.key,
    shortcode: item.shortcode,
  );
}

/// The chips under a message: one per reaction with its count (the user's
/// own reactions highlighted; tap to add or take back), then a button to
/// add another. Messages without reactions show nothing here; they're
/// reacted to from the hover toolbar or the long-press sheet.
class ReactionRow extends StatelessWidget {
  final Event event;
  final Timeline timeline;

  const ReactionRow({required this.event, required this.timeline, super.key});

  @override
  Widget build(BuildContext context) {
    final groups = reactionGroups(event, timeline);
    final canReact = event.room.canSendEvent(EventTypes.Reaction);
    if (groups.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final g in groups)
            _ReactionChip(
              group: g,
              client: event.room.client,
              onTap: canReact
                  ? () => toggleReaction(context, event, timeline, g.key)
                  : null,
            ),
          if (canReact)
            _AddReactionChip(
              onTap: () => pickReaction(context, event, timeline),
            ),
        ],
      ),
    );
  }
}

class _ReactionChip extends StatelessWidget {
  final ReactionGroup group;
  final Client client;
  final VoidCallback? onTap;

  const _ReactionChip({
    required this.group,
    required this.client,
    required this.onTap,
  });

  String _who() {
    final names = [
      for (final e in group.events)
        e.senderId == client.userID
            ? 'You'
            : e.senderFromMemoryOrFallback.calcDisplayname(),
    ];
    final shown = names.length > 8
        ? '${names.take(8).join(', ')} and ${names.length - 8} more'
        : names.join(', ');
    final code = group.events.map(reactionShortcode).nonNulls.firstOrNull;
    final label = group.key.startsWith('mxc://')
        ? (code != null ? ':$code:' : 'a custom emoji')
        : group.key;
    return '$shown reacted with $label';
  }

  /// What a custom emoji chip shows if its picture can't load.
  String _customAlt() {
    final code = group.events.map(reactionShortcode).nonNulls.firstOrNull;
    return code != null ? ':$code:' : '';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final mine = group.mine != null;
    final key = group.key;
    return Tooltip(
      message: _who(),
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: mine ? c.accent.withValues(alpha: 0.18) : c.input,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: mine ? c.accent : c.input),
        ),
        child: InkWell(
          mouseCursor: clickCursor,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (key.startsWith('mxc://'))
                  ValueListenableBuilder<double>(
                    valueListenable: EmoteSizePrefs.reaction,
                    builder: (context, height, _) => InlineMxcImage(
                      client: client,
                      mxc: Uri.parse(key),
                      height: height,
                      alt: _customAlt(),
                    ),
                  )
                else
                  ValueListenableBuilder<SystemEmojiSize>(
                    valueListenable: EmoteSizePrefs.systemEffective,
                    builder: (context, size, _) {
                      // Text reactions ("lol") keep the text size.
                      final runs = splitEmojiRuns(key.trim());
                      final emojiOnly = runs.length == 1 && runs.single.$2;
                      final height = emojiOnly ? size.reaction : null;
                      return ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: height == null
                                ? 15
                                : EmoteSizePrefs.emojiFontSize(
                                    height: height,
                                    textScale:
                                        MediaQuery.textScalerOf(context)
                                            .scale(100) /
                                        100,
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                const SizedBox(width: 5),
                Text(
                  '${group.events.length}',
                  style: TextStyle(
                    color: mine ? c.accent : c.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddReactionChip extends StatelessWidget {
  final VoidCallback onTap;

  const _AddReactionChip({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Tooltip(
      message: 'Add reaction',
      child: Material(
        color: c.input,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          mouseCursor: clickCursor,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Icon(Icons.add_reaction_outlined, size: 18, color: c.muted),
          ),
        ),
      ),
    );
  }
}

/// The shortcode of the custom emoji [mxc] in the packs usable in [room]
/// (or, failing that, any pack the user can see), for tooltips and for the
/// reaction's `shortcode` field.
String? emoteShortcode(Room room, String mxc) {
  String? find(List<PackRef> packs) {
    for (final p in packs) {
      for (final e in p.content.images.entries) {
        if (e.value.url.toString() == mxc) return e.key;
      }
    }
    return null;
  }

  return find(availablePacks(room)) ?? find(allKnownPacks(room.client));
}

/// One of the user's recently used emoji as a button in the message hover
/// toolbar: the same size as the toolbar's icons, whatever the emoji size
/// settings and text zoom say. Tapping reacts with it, or takes the
/// reaction back if the user already reacted with it.
class HoverReactionButton extends StatelessWidget {
  final Event event;
  final Timeline timeline;
  final String reactionKey;

  /// A custom emoji's shortcode, when known; otherwise looked up in the
  /// room's packs.
  final String? shortcode;

  /// Glyph height, matching the toolbar's icon size.
  final double size;

  const HoverReactionButton({
    required this.event,
    required this.timeline,
    required this.reactionKey,
    this.shortcode,
    this.size = 19,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final room = event.room;
    final custom = reactionKey.startsWith('mxc://');
    final shortcode = custom
        ? emoteShortcode(room, reactionKey) ?? this.shortcode
        : null;
    final mine = reactionGroups(
      event,
      timeline,
    ).any((g) => g.key == reactionKey && g.mine != null);
    final label = custom ? ':${shortcode ?? 'custom emoji'}:' : reactionKey;
    final Widget glyph = custom
        ? FittedBox(
            fit: BoxFit.scaleDown,
            child: InlineMxcImage(
              client: room.client,
              mxc: Uri.parse(reactionKey),
              height: size,
              alt: label,
            ),
          )
        // Fixed size: ignores the emoji size sliders and the text zoom.
        : Text(
            reactionKey,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: size / EmoteSizePrefs.emojiGlyphHeight,
              height: 1,
            ),
          );
    return IconButton(
      tooltip: mine ? 'Remove $label reaction' : 'React with $label',
      visualDensity: VisualDensity.compact,
      iconSize: size,
      isSelected: mine,
      style: mine
          ? IconButton.styleFrom(
              backgroundColor: c.accent.withValues(alpha: 0.2),
            )
          : null,
      onPressed: () => toggleReaction(
        context,
        event,
        timeline,
        reactionKey,
        shortcode: shortcode,
      ),
      icon: SizedBox.square(
        dimension: size,
        child: OverflowBox(
          maxWidth: size * 1.5,
          maxHeight: size * 1.5,
          child: Center(child: glyph),
        ),
      ),
    );
  }
}
