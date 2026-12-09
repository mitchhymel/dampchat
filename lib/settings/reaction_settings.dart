import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../messages/emoji_picker.dart';
import '../messages/quick_reaction.dart';
import '../theme/dampchat_theme.dart';
import 'emoji_picker_prefs.dart';
import 'emote_size_settings.dart';
import 'setting_anchor.dart';

/// Settings › Reactions: what double-tapping a message does. Saved in
/// account data, so it's the same on every device.
class ReactionSettings extends StatefulWidget {
  final Client client;

  const ReactionSettings({required this.client, super.key});

  @override
  State<ReactionSettings> createState() => _ReactionSettingsState();
}

class _ReactionSettingsState extends State<ReactionSettings> {
  late final StreamSubscription<SyncUpdate> _sync;

  /// Shown until the server echoes the change back.
  QuickReaction? _pending;

  Client get client => widget.client;
  QuickReaction get _current => _pending ?? QuickReaction.of(client);

  @override
  void initState() {
    super.initState();
    _sync = client.onSync.stream
        .where(
          (s) =>
              s.accountData?.any((e) => e.type == quickReactionType) ?? false,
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

  Future<void> _save(QuickReaction r) async {
    setState(() => _pending = r);
    try {
      await r.save(client);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't save: $e")));
    }
  }

  Future<void> _choose() async {
    final item = await showEmojiPicker(
      context,
      client: client,
      // Any custom emoji from any room or space the user is in.
      packs: allKnownPacks(client),
    );
    if (item == null) return;
    await _save(
      QuickReaction(
        key: item.key,
        shortcode: item.shortcode,
        enabled: _current.enabled,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final r = _current;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Reactions'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SettingAnchor(
            id: 'reactions.double-tap',
            child: SwitchListTile(
              value: r.enabled,
              onChanged: (v) => _save(
                QuickReaction(key: r.key, shortcode: r.shortcode, enabled: v),
              ),
              title: const Text('Double-tap to react'),
              subtitle: const Text(
                'Double-tap (or double-click) a message to add your reaction',
              ),
            ),
          ),
          SettingAnchor(
            id: 'reactions.double-tap-emoji',
            child: ListTile(
              enabled: r.enabled,
              title: const Text('Double-tap reaction'),
              subtitle: Text(
                r.isCustom
                    ? '${r.label} · custom emoji'
                    : 'Any emoji, or a custom emoji from one of your packs',
              ),
              trailing: Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.input,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ReactionGlyph(
                  client: client,
                  reactionKey: r.key,
                  size: 28,
                  alt: r.label,
                ),
              ),
              onTap: _choose,
            ),
          ),
          if (r.isCustom)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Custom emoji reactions show as images in dampchat and other '
                'apps that support image packs; others show the name.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Custom emoji size',
              style: TextStyle(
                color: c.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          EmoteSizeSettings(client: client),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'System emoji size',
              style: TextStyle(
                color: c.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SystemEmojiSizeSettings(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Emoji picker',
              style: TextStyle(
                color: c.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SettingAnchor(
            id: 'reactions.picker-size',
            child: EmojiPickerSizeSettings(client: client),
          ),
          const SettingAnchor(
            id: 'reactions.picker-sort',
            child: EmoteSortSetting(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Emoji picker sizes and sorting are saved on this device only.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
