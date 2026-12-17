import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/emote_cache.dart';
import '../theme/dampchat_theme.dart';
import 'emoji_picker_prefs.dart';
import 'emote_cache_settings.dart';
import 'emote_size_settings.dart';
import 'reaction_bar_setting.dart';
import 'recent_emoji_sizing_setting.dart';
import 'setting_anchor.dart';

/// Settings › Reactions: custom and system emoji sizes and the emoji
/// picker.
class ReactionSettings extends StatelessWidget {
  final Client client;

  const ReactionSettings({required this.client, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Reactions'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'What double tap, triple tap and swipes do to a message is in '
              'Settings › Gestures.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Quick reactions',
              style: TextStyle(
                color: c.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SettingAnchor(
            id: 'reactions.quick-bar',
            child: ReactionBarSetting(client: client),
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
              'Emoji suggestions',
              style: TextStyle(
                color: c.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SettingAnchor(
            id: 'reactions.emoji-without-colon',
            child: WordEmojiSetting(),
          ),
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
          SettingAnchor(
            id: 'reactions.recent-sizing',
            child: RecentEmojiSizingSetting(client: client),
          ),
          const SettingAnchor(
            id: 'reactions.picker-sort',
            child: EmoteSortSetting(),
          ),
          const SettingAnchor(
            id: 'reactions.picker-resize',
            child: PickerResizeSetting(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Emoji suggestions, picker sizes and sorting are saved on this '
              'device only.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          if (EmoteCache.supported)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'Custom emoji downloads',
                style: TextStyle(
                  color: c.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const EmoteCacheSettings(),
        ],
      ),
    );
  }
}
