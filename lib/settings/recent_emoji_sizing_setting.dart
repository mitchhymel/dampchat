import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../formatting/formatted_body.dart';
import '../messages/emoji_picker.dart';
import '../theme/dampchat_theme.dart';
import 'emoji_picker_prefs.dart';

/// Settings › Reactions: how the picker's "Recently used" tab sizes custom
/// emoji next to system emoji, with a preview as wide as the picker is on
/// a wide window.
class RecentEmojiSizingSetting extends StatelessWidget {
  final Client client;

  const RecentEmojiSizingSetting({required this.client, super.key});

  static const _samples = ['😂', '👍', '🔥', '❤️', '🎉', '😎', '🤔', '🍕'];

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final emotes = [
      for (final p in allKnownPacks(client))
        for (final img in p.imagesFor(ImagePackUsage.emoticon).values) img.url,
    ].take(6).toList();
    // Custom and system mixed the way a real history might be.
    const pattern = [true, false, false, true, false, true, true, false];
    final preview = [for (var i = 0; i < 16; i++) pattern[i % pattern.length]];
    return ValueListenableBuilder<RecentEmojiSizing>(
      valueListenable: EmojiPickerPrefs.recentSizing,
      builder: (context, sizing, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ListTile(
            title: Text('Recently used sizes'),
            subtitle: Text(
              'The first tab of the picker mixes custom and system emoji, '
              'which can be set to different sizes above.',
            ),
          ),
          RadioGroup<RecentEmojiSizing>(
            groupValue: sizing,
            onChanged: (s) {
              if (s != null) EmojiPickerPrefs.setRecentSizing(s);
            },
            child: Column(
              children: [
                for (final s in RecentEmojiSizing.values)
                  RadioListTile<RecentEmojiSizing>(
                    value: s,
                    dense: true,
                    title: Text(s.label),
                    subtitle: Text(s.description),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth.clamp(0.0, 400.0);
                  return Container(
                    width: width,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: c.sidebar,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ValueListenableBuilder<int>(
                      valueListenable: EmojiPickerPrefs.customColumns,
                      builder: (context, customColumns, _) =>
                          ValueListenableBuilder<int>(
                            valueListenable: EmojiPickerPrefs.systemColumns,
                            builder: (context, systemColumns, _) =>
                                MixedEmojiWrap(
                                  width: width - 16,
                                  count: preview.length,
                                  isCustom: (i) => preview[i],
                                  customColumns: customColumns,
                                  systemColumns: systemColumns,
                                  sizing: sizing,
                                  cell: (i, size) => Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: preview[i]
                                          ? (emotes.isEmpty
                                                ? Icon(
                                                    Icons.image_outlined,
                                                    size: emoteImageSize(size),
                                                    color: c.muted,
                                                  )
                                                : InlineMxcImage(
                                                    client: client,
                                                    mxc:
                                                        emotes[i %
                                                            emotes.length],
                                                    height: emoteImageSize(
                                                      size,
                                                    ),
                                                    alt: '',
                                                  ))
                                          : Text(
                                              _samples[i % _samples.length],
                                              style: TextStyle(
                                                fontSize: emojiFontSize(size),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                          ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
