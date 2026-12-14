import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../messages/emoji_picker.dart';
import '../messages/quick_reaction.dart';
import '../messages/reaction_bar.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';

/// Settings › Reactions › Quick reactions: whether the desktop hover bar
/// and the phone long-press bar offer the emoji the user uses, or six the
/// user picks (the first three on desktop). Saved in account data, so it's
/// the same on every device.
class ReactionBarSetting extends StatefulWidget {
  final Client client;

  const ReactionBarSetting({required this.client, super.key});

  @override
  State<ReactionBarSetting> createState() => _ReactionBarSettingState();
}

class _ReactionBarSettingState extends State<ReactionBarSetting> {
  late final StreamSubscription<SyncUpdate> _sync;

  /// Shown until the server echoes the change back.
  ReactionBar? _pending;

  Client get client => widget.client;
  ReactionBar get _current => _pending ?? ReactionBar.of(client);

  @override
  void initState() {
    super.initState();
    _sync = client.onSync.stream
        .where(
          (s) => s.accountData?.any((e) => e.type == reactionBarType) ?? false,
        )
        .listen((_) {
          if (mounted) setState(() => _pending = null);
        });
  }

  @override
  void dispose() {
    _sync.cancel();
    super.dispose();
  }

  Future<void> _save(ReactionBar next) async {
    setState(() => _pending = next);
    try {
      await next.save(client);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't save: $e")));
    }
  }

  Future<void> _pick(int slot) async {
    final item = await showEmojiPicker(
      context,
      client: client,
      // Any custom emoji from any room or space the user is in.
      packs: allKnownPacks(client),
    );
    if (item == null || !mounted) return;
    await _save(
      _current.withSlot(
        slot,
        ReactionBarEmoji(item.key, shortcode: item.shortcode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final bar = _current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ListTile(
          title: Text('Quick reaction emoji'),
          subtitle: Text(
            'The emoji in the hover bar beside a message on desktop, and at '
            'the top of the menu when you long press a message on a phone.',
          ),
        ),
        RadioGroup<bool>(
          groupValue: bar.useChosen,
          onChanged: (v) {
            if (v != null && v != bar.useChosen) {
              _save(bar.copyWith(useChosen: v));
            }
          },
          child: const Column(
            children: [
              RadioListTile<bool>(
                value: false,
                dense: true,
                title: Text('Most used'),
                subtitle: Text(
                  'Desktop shows the 3 emoji you used last. Phones show your '
                  'double tap reaction and your most used emoji.',
                ),
              ),
              RadioListTile<bool>(
                value: true,
                dense: true,
                title: Text('Choose my own'),
                subtitle: Text(
                  'Pick 6 emoji. Desktop shows the first 3, phones show all '
                  '6.',
                ),
              ),
            ],
          ),
        ),
        if (bar.useChosen)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (var i = 0; i < bar.chosen.length; i++) ...[
                      // A gap between what desktop shows and the rest.
                      if (i == hoverCount) const SizedBox(width: 12),
                      _Slot(
                        client: client,
                        emoji: bar.chosen[i],
                        desktop: i < hoverCount,
                        onTap: () => _pick(i),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Tap one to change it. The highlighted 3 show on desktop. '
                  'Picking one that is already in the bar swaps the two.',
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Slot extends StatelessWidget {
  final Client client;
  final ReactionBarEmoji emoji;

  /// One of the first three, shown on desktop too.
  final bool desktop;
  final VoidCallback onTap;

  const _Slot({
    required this.client,
    required this.emoji,
    required this.desktop,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final label = emoji.isCustom
        ? ':${emoji.shortcode ?? 'custom emoji'}:'
        : emoji.key;
    return Tooltip(
      message: 'Change $label',
      child: Material(
        color: desktop ? c.accent.withValues(alpha: 0.15) : c.input,
        shape: CircleBorder(
          side: BorderSide(color: desktop ? c.accent : c.input),
        ),
        child: InkWell(
          mouseCursor: clickCursor,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: ReactionGlyph(
                client: client,
                reactionKey: emoji.key,
                size: emoji.isCustom ? 28 : 24,
                alt: label,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
