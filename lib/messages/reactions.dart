import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/formatted_body.dart';
import '../theme/dampchat_theme.dart';
import 'emoji_picker.dart';
import 'recent_emoji.dart';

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

/// Adds the user's [key] reaction to [event], or takes it back if they
/// already reacted with it.
Future<void> toggleReaction(
  BuildContext context,
  Event event,
  Timeline timeline,
  String key,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final mine = reactionGroups(
    event,
    timeline,
  ).where((g) => g.key == key).firstOrNull?.mine;
  try {
    if (mine != null) {
      await mine.redactEvent();
    } else {
      await event.room.sendReaction(event.eventId, key);
      await recordEmojiUse(event.room.client, key);
    }
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't update the reaction: $e")),
    );
  }
}

/// Opens the picker and reacts to [event] with the choice.
Future<void> pickReaction(
  BuildContext context,
  Event event,
  Timeline timeline,
) async {
  final key = await showEmojiPicker(context, client: event.room.client);
  if (key == null || !context.mounted) return;
  await toggleReaction(context, event, timeline, key);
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
    final label = group.key.startsWith('mxc://')
        ? (group.events.first.content.tryGet<String>('shortcode') ??
              'a custom emoji')
        : group.key;
    return '$shown reacted with $label';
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
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (key.startsWith('mxc://'))
                  InlineMxcImage(
                    client: client,
                    mxc: Uri.parse(key),
                    height: 18,
                    alt: key,
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15),
                    ),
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
