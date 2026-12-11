import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../messages/emoji_picker.dart';
import '../messages/message_gestures.dart';
import '../messages/quick_reaction.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/edge_swipe_back.dart';
import 'setting_anchor.dart';

/// Settings › Gestures: what double-tapping, triple-tapping and swiping a
/// message does. Saved in account data, so it's the same on every device.
class GestureSettings extends StatefulWidget {
  final Client client;

  const GestureSettings({required this.client, super.key});

  @override
  State<GestureSettings> createState() => _GestureSettingsState();
}

class _GestureSettingsState extends State<GestureSettings> {
  late final StreamSubscription<SyncUpdate> _sync;

  /// Shown until the server echoes the change back.
  MessageGestures? _pending;

  Client get client => widget.client;
  MessageGestures get _current => _pending ?? MessageGestures.of(client);

  @override
  void initState() {
    super.initState();
    _sync = client.onSync.stream
        .where(
          (s) =>
              s.accountData?.any((e) => e.type == messageGesturesType) ?? false,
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

  Future<void> _save(MessageGesture g, GestureAction a) async {
    final next = _current.withAction(g, a);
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

  /// Picks the emoji [g] reacts with, and makes it react.
  Future<void> _chooseEmoji(MessageGesture g) async {
    final item = await showEmojiPicker(
      context,
      client: client,
      // Any custom emoji from any room or space the user is in.
      packs: allKnownPacks(client),
    );
    if (item == null) return;
    await _save(
      g,
      _current[g].copyWith(
        kind: GestureActionKind.react,
        key: item.key,
        shortcode: item.shortcode,
      ),
    );
  }

  Future<void> _chooseAction(MessageGesture g) async {
    final current = _current[g];
    final c = DampColors.of(context);
    final picked = await showModalBottomSheet<GestureActionKind>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.sidebar,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  g.label,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final kind in GestureActionKind.values)
                ListTile(
                  leading: Icon(
                    kind == current.kind ? Icons.check : _iconFor(kind),
                    color: kind == current.kind ? c.accent : c.muted,
                  ),
                  title: Text(
                    kind == GestureActionKind.react
                        ? 'React with an emoji'
                        : kind.label,
                    style: TextStyle(color: c.text),
                  ),
                  trailing: kind == GestureActionKind.react
                      ? _EmojiBox(client: client, action: current, size: 22)
                      : null,
                  onTap: () => Navigator.pop(context, kind),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await _save(g, current.copyWith(kind: picked));
  }

  static IconData _iconFor(GestureActionKind kind) => switch (kind) {
    GestureActionKind.off => Icons.block,
    GestureActionKind.react => Icons.add_reaction_outlined,
    GestureActionKind.reply => Icons.reply,
    GestureActionKind.thread => Icons.forum_outlined,
    GestureActionKind.edit => Icons.edit_outlined,
    GestureActionKind.menu => Icons.more_horiz,
    GestureActionKind.save => Icons.bookmark_border,
  };

  Widget _tile(MessageGesture g) {
    final c = DampColors.of(context);
    final a = _current[g];
    final react = a.kind == GestureActionKind.react;
    return ListTile(
      leading: Icon(_gestureIcon(g), color: c.muted),
      title: Text(g.label),
      subtitle: Text(
        '${a.summary}${react && a.isCustom ? ' (custom emoji)' : ''}\n${g.hint}',
      ),
      isThreeLine: true,
      trailing: react
          ? Tooltip(
              message: 'Change emoji',
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _chooseEmoji(g),
                child: _EmojiBox(client: client, action: a, size: 28),
              ),
            )
          : Icon(Icons.chevron_right, color: c.muted),
      onTap: () => _chooseAction(g),
    );
  }

  static IconData _gestureIcon(MessageGesture g) => switch (g) {
    MessageGesture.doubleTap => Icons.touch_app_outlined,
    MessageGesture.tripleTap => Icons.ads_click,
    MessageGesture.swipeRight => Icons.swipe_right_outlined,
    MessageGesture.swipeLeft => Icons.swipe_left_outlined,
  };

  Widget _heading(String text) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          color: c.accent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: const Text('Gestures')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              'Choose what happens when you tap or swipe a message. Each can '
              'react with an emoji, start a reply or a thread, edit your own '
              'message, open the message menu, or do nothing.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          _heading('Taps'),
          SettingAnchor(
            id: 'gestures.double-tap',
            child: _tile(MessageGesture.doubleTap),
          ),
          SettingAnchor(
            id: 'gestures.triple-tap',
            child: _tile(MessageGesture.tripleTap),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'When triple tap does something, a double tap waits a moment '
              'to see whether a third tap follows.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          _heading('Swipes'),
          SettingAnchor(
            id: 'gestures.swipe-right',
            child: _tile(MessageGesture.swipeRight),
          ),
          SettingAnchor(
            id: 'gestures.swipe-left',
            child: _tile(MessageGesture.swipeLeft),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Swipes work with a finger or pen. With a mouse, dragging '
              'across a message selects its text instead.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          if (EdgeSwipeBackPrefs.supported) ...[
            _heading('Screen edges'),
            SettingAnchor(
              id: 'gestures.edge-swipe-back',
              child: ValueListenableBuilder<bool>(
                valueListenable: EdgeSwipeBackPrefs.enabled,
                builder: (context, on, _) => SwitchListTile(
                  value: on,
                  onChanged: EdgeSwipeBackPrefs.setEnabled,
                  secondary: Icon(Icons.arrow_back, color: c.muted),
                  title: const Text('Swipe from the edge to go back'),
                  subtitle: const Text(
                    'In a room, swipe in from the left or right edge of the '
                    'screen to return to the room list. Only on this device.',
                  ),
                ),
              ),
            ),
          ],
          if (MessageGesture.values.any(
            (g) =>
                _current[g].isCustom &&
                _current[g].kind == GestureActionKind.react,
          ))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Custom emoji reactions show as images in dampchat and other '
                'apps that support image packs; others show the name.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

/// The emoji a gesture reacts with, in a rounded box.
class _EmojiBox extends StatelessWidget {
  final Client client;
  final GestureAction action;
  final double size;

  const _EmojiBox({
    required this.client,
    required this.action,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final box = size + 16;
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.input,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ReactionGlyph(
        client: client,
        reactionKey: action.key,
        size: size,
        alt: action.emojiLabel,
      ),
    );
  }
}
