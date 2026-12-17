import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../emotes/image_packs.dart';
import '../formatting/formatted_body.dart';
import '../theme/dampchat_theme.dart';

/// How custom emoji are ordered inside each pack in the emoji picker.
enum EmoteSort {
  /// The ones you used most recently first, then the rest A to Z.
  recent('Recently used'),

  /// The ones you used most often first (ties go to the more recent),
  /// then the rest A to Z.
  mostUsed('Most used'),

  /// A to Z by shortcode.
  alphabetical('Alphabetical');

  final String label;
  const EmoteSort(this.label);
}

/// How the picker's "Recently used" tab sizes custom and system emoji,
/// which sit side by side there but can be set to different sizes
/// (Custom / System emoji per row).
enum RecentEmojiSizing {
  /// Custom emoji shrink or grow to the system emoji size: a plain grid.
  customAsSystem(
    'Custom at system size',
    'Custom emoji take the system emoji size, in a regular grid.',
  ),

  /// System emoji shrink or grow to the custom emoji size: a plain grid.
  systemAsCustom(
    'System at custom size',
    'System emoji take the custom emoji size, in a regular grid.',
  ),

  /// Each kind keeps its own size; rows flow like text, so they don't line
  /// up in straight columns.
  ownSizes(
    'Each at its own size',
    'Both keep the sizes set above, in a staggered layout instead of '
        'straight rows and columns.',
  );

  final String label;
  final String description;
  const RecentEmojiSizing(this.label, this.description);
}

/// How many emoji fit in a row of the emoji picker, separately for custom
/// emoji (image packs, usually more detailed, so often wanted bigger) and
/// system (Unicode) emoji. Fewer per row makes each one bigger; cells stay
/// square. Kept on this device, since a phone and a desktop want different
/// sizes.
class EmojiPickerPrefs {
  EmojiPickerPrefs._();

  static const minColumns = 3;
  static const maxColumns = 12;
  static const defaultCustomColumns = 6;
  static const defaultSystemColumns = 8;

  static const _customKey = 'emoji_picker.columns_custom';
  static const _systemKey = 'emoji_picker.columns_system';
  static const _sortKey = 'emoji_picker.custom_sort';
  static const _wordKey = 'composer.emoji_without_colon';
  static const _recentSizingKey = 'emoji_picker.recent_sizing';
  static const _widthKey = 'emoji_picker.dialog_width';
  static const _heightKey = 'emoji_picker.dialog_height';
  static const _growKey = 'emoji_picker.resize_grows_emoji';

  /// Size of the emoji picker dialog on wide windows until it's resized.
  static const defaultDialogSize = Size(400, 460);

  /// The smallest the picker dialog can be dragged to.
  static const minDialogSize = Size(300, 320);

  static final _store = SharedPreferencesAsync();
  static ValueNotifier<int>? _custom;
  static ValueNotifier<int>? _system;
  static ValueNotifier<EmoteSort>? _sort;
  static ValueNotifier<bool>? _word;
  static ValueNotifier<RecentEmojiSizing>? _recentSizing;
  static Size? _dialogSize;
  static ValueNotifier<bool>? _grow;

  static ValueNotifier<int> _load(String key, int fallback) {
    final n = ValueNotifier(fallback);
    () async {
      try {
        final saved = await _store.getInt(key);
        if (saved != null) n.value = saved.clamp(minColumns, maxColumns);
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }

  /// Custom emoji per row.
  static ValueListenable<int> get customColumns =>
      _custom ??= _load(_customKey, defaultCustomColumns);

  /// System (Unicode) emoji per row.
  static ValueListenable<int> get systemColumns =>
      _system ??= _load(_systemKey, defaultSystemColumns);

  /// How custom emoji are ordered in the picker. Kept on this device.
  static ValueListenable<EmoteSort> get customSort => _sort ??= () {
    final n = ValueNotifier(EmoteSort.recent);
    () async {
      try {
        final saved = await _store.getString(_sortKey);
        n.value =
            EmoteSort.values.where((s) => s.name == saved).firstOrNull ??
            n.value;
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  /// How "Recently used" sizes custom next to system emoji. Kept on this
  /// device, like the per-row sizes it depends on.
  static ValueListenable<RecentEmojiSizing> get recentSizing =>
      _recentSizing ??= () {
        final n = ValueNotifier(RecentEmojiSizing.customAsSystem);
        () async {
          try {
            final saved = await _store.getString(_recentSizingKey);
            n.value =
                RecentEmojiSizing.values
                    .where((s) => s.name == saved)
                    .firstOrNull ??
                n.value;
          } catch (_) {
            // Keep the default.
          }
        }();
        return n;
      }();

  static Future<void> setRecentSizing(RecentEmojiSizing value) async {
    recentSizing;
    _recentSizing!.value = value;
    await _store.setString(_recentSizingKey, value.name);
  }

  /// Whether the composer suggests emoji for a plain word being typed,
  /// without a leading `:` ("pizz" offers 🍕). Kept on this device.
  static ValueListenable<bool> get suggestWithoutColon => _word ??= () {
    final n = ValueNotifier(true);
    () async {
      try {
        n.value = await _store.getBool(_wordKey) ?? n.value;
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  static Future<void> setSuggestWithoutColon(bool value) async {
    suggestWithoutColon;
    _word!.value = value;
    await _store.setBool(_wordKey, value);
  }

  /// The size the emoji picker dialog was last dragged to on this device
  /// (wide windows only), or [defaultDialogSize].
  static Future<Size> dialogSize() async {
    if (_dialogSize != null) return _dialogSize!;
    try {
      final w = await _store.getDouble(_widthKey);
      final h = await _store.getDouble(_heightKey);
      if (w != null && h != null) return _dialogSize = Size(w, h);
    } catch (_) {
      // Keep the default.
    }
    return _dialogSize = defaultDialogSize;
  }

  static Future<void> setDialogSize(Size size) async {
    _dialogSize = size;
    await _store.setDouble(_widthKey, size.width);
    await _store.setDouble(_heightKey, size.height);
  }

  /// Whether resizing the picker dialog makes the emoji bigger or smaller
  /// (the same number per row at any size) instead of fitting more or
  /// fewer of them per row at the same size. Kept on this device.
  static ValueListenable<bool> get resizeGrowsEmoji => _grow ??= () {
    final n = ValueNotifier(false);
    () async {
      try {
        n.value = await _store.getBool(_growKey) ?? n.value;
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  static Future<void> setResizeGrowsEmoji(bool value) async {
    resizeGrowsEmoji;
    _grow!.value = value;
    await _store.setBool(_growKey, value);
  }

  static Future<void> setCustomSort(EmoteSort value) async {
    customSort;
    _sort!.value = value;
    await _store.setString(_sortKey, value.name);
  }

  static Future<void> setCustomColumns(int value) async {
    customColumns;
    _custom!.value = value;
    await _store.setInt(_customKey, value);
  }

  static Future<void> setSystemColumns(int value) async {
    systemColumns;
    _system!.value = value;
    await _store.setInt(_systemKey, value);
  }
}

/// Font size of a Unicode emoji in a picker cell [cell] pixels wide.
double emojiFontSize(double cell) => (cell * 0.58).clamp(12.0, 96.0);

/// Height of a custom emoji image in a picker cell [cell] pixels wide.
double emoteImageSize(double cell) => (cell * 0.68).clamp(14.0, 112.0);

/// Settings › Reactions: how custom emoji are ordered in the picker.
class EmoteSortSetting extends StatelessWidget {
  const EmoteSortSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EmoteSort>(
      valueListenable: EmojiPickerPrefs.customSort,
      builder: (context, sort, _) => ListTile(
        title: const Text('Sort custom emoji'),
        subtitle: const Text(
          'Order of the emoji in each image pack. Recently used puts the '
          'ones you picked last first, Most used the ones you pick most '
          'often, then the rest A to Z.',
        ),
        trailing: DropdownButton<EmoteSort>(
          value: sort,
          underline: const SizedBox.shrink(),
          items: [
            for (final s in EmoteSort.values)
              DropdownMenuItem(value: s, child: Text(s.label)),
          ],
          onChanged: (s) {
            if (s != null) EmojiPickerPrefs.setCustomSort(s);
          },
        ),
      ),
    );
  }
}

/// Settings › Reactions: what resizing the emoji picker does.
class PickerResizeSetting extends StatelessWidget {
  const PickerResizeSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: EmojiPickerPrefs.resizeGrowsEmoji,
      builder: (context, grow, _) => ListTile(
        title: const Text('Resizing the picker'),
        subtitle: const Text(
          'On wide windows, drag the emoji picker\'s edges to resize it. '
          'Show more emoji keeps them the same size and fits more in each '
          'row; Bigger emoji keeps the emoji per row above and scales them '
          'with the picker.',
        ),
        trailing: DropdownButton<bool>(
          value: grow,
          underline: const SizedBox.shrink(),
          items: const [
            DropdownMenuItem(value: false, child: Text('Show more emoji')),
            DropdownMenuItem(value: true, child: Text('Bigger emoji')),
          ],
          onChanged: (v) {
            if (v != null) EmojiPickerPrefs.setResizeGrowsEmoji(v);
          },
        ),
      ),
    );
  }
}

/// Settings › Reactions: suggest emoji while typing a plain word.
class WordEmojiSetting extends StatelessWidget {
  const WordEmojiSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: EmojiPickerPrefs.suggestWithoutColon,
      builder: (context, on, _) => SwitchListTile(
        title: const Text('Suggest emoji without a ":"'),
        subtitle: const Text(
          'When you pause on a word of 3 or more letters that starts an '
          'emoji name, show matching emoji above the text box. Tap one, or '
          'press Tab to use the highlighted one. Enter still sends and the '
          'arrow keys still move the cursor. Typing ":name" always '
          'suggests emoji.',
        ),
        value: on,
        onChanged: EmojiPickerPrefs.setSuggestWithoutColon,
      ),
    );
  }
}

/// Settings › Reactions: the two "per row" sliders, each with a preview row
/// as wide as the picker is on a wide window.
class EmojiPickerSizeSettings extends StatelessWidget {
  final Client client;

  const EmojiPickerSizeSettings({required this.client, super.key});

  static const _samples = [
    '😀',
    '😂',
    '🥰',
    '😎',
    '🤔',
    '👍',
    '🎉',
    '🔥',
    '❤️',
    '🐶',
    '🍕',
    '⚽',
  ];

  @override
  Widget build(BuildContext context) {
    // A few of the user's own custom emoji to preview with.
    final emotes = [
      for (final p in allKnownPacks(client))
        for (final img in p.imagesFor(ImagePackUsage.emoticon).values) img.url,
    ].take(EmojiPickerPrefs.maxColumns).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ColumnsSetting(
          title: 'Custom emoji per row',
          subtitle:
              'Emoji from image packs in the emoji picker. Fewer per row '
              'makes each one bigger and easier to pick.',
          columns: EmojiPickerPrefs.customColumns,
          onChanged: EmojiPickerPrefs.setCustomColumns,
          cell: (i, size) => emotes.isEmpty
              ? Icon(
                  Icons.image_outlined,
                  size: emoteImageSize(size),
                  color: DampColors.of(context).muted,
                )
              : InlineMxcImage(
                  client: client,
                  mxc: emotes[i % emotes.length],
                  height: emoteImageSize(size),
                  alt: '',
                ),
        ),
        _ColumnsSetting(
          title: 'System emoji per row',
          subtitle: 'Regular emoji in the emoji picker.',
          columns: EmojiPickerPrefs.systemColumns,
          onChanged: EmojiPickerPrefs.setSystemColumns,
          cell: (i, size) => Text(
            _samples[i % _samples.length],
            style: TextStyle(fontSize: emojiFontSize(size)),
          ),
        ),
      ],
    );
  }
}

class _ColumnsSetting extends StatelessWidget {
  final String title;
  final String subtitle;
  final ValueListenable<int> columns;
  final ValueChanged<int> onChanged;
  final Widget Function(int index, double size) cell;

  const _ColumnsSetting({
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.onChanged,
    required this.cell,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: columns,
      builder: (context, n, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(title),
            subtitle: Text(subtitle),
            trailing: Text(
              '$n',
              style: TextStyle(
                color: c.text,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Slider(
            value: n.toDouble(),
            min: EmojiPickerPrefs.minColumns.toDouble(),
            max: EmojiPickerPrefs.maxColumns.toDouble(),
            divisions:
                EmojiPickerPrefs.maxColumns - EmojiPickerPrefs.minColumns,
            label: '$n per row',
            onChanged: (v) => onChanged(v.round()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth.clamp(0.0, 400.0);
                  final size = (width - 16) / n;
                  return Container(
                    width: width,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: c.sidebar,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < n; i++)
                          SizedBox.square(
                            dimension: size,
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: cell(i, size),
                              ),
                            ),
                          ),
                      ],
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
