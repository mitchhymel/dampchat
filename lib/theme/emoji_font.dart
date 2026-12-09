import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bundled Noto Color Emoji (Google, SIL Open Font License, see
/// assets/fonts/NotoColorEmoji-OFL.txt), so every emoji up to Unicode 17
/// draws the same everywhere instead of as an empty box.
///
/// Windows' Segoe UI Emoji stops at Unicode 13 and has no flags, older
/// Android phones and Linux desktops lag too. The file is Google's vector
/// (COLRv1) build converted to flat color layers (COLRv0) by
/// tool/emoji_font/colr1_to_colr0.py, so emoji are vector and sharp at any
/// size: Windows 10's DirectWrite draws COLRv1 and SVG glyphs blank, and
/// Google's bitmap (CBDT) build looks soft next to text.
/// Apple Color Emoji is already complete, so iOS/macOS keep the system font.
/// Web skips it too: CanvasKit already falls back to Noto Color Emoji from
/// Google Fonts, loading only the pieces it needs instead of this 4 MB file.
abstract final class EmojiFont {
  static const family = 'Noto Color Emoji';
  static const _asset = 'assets/fonts/NotoColorEmoji.ttf';

  static bool _loaded = false;

  static bool get _supported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.linux ||
        TargetPlatform.android ||
        TargetPlatform.fuchsia => true,
        TargetPlatform.iOS || TargetPlatform.macOS => false,
      };

  /// The font families to put after the main font in every text style, so
  /// emoji it doesn't have come from the bundled font. Empty until [load]
  /// ran, and on platforms that use the system emoji font.
  static List<String> get fallback => _loaded ? const [family] : const [];

  /// Registers the bundled font. Call once in main() before runApp.
  static Future<void> load() async {
    if (_loaded || !_supported) return;
    try {
      await (FontLoader(family)..addFont(rootBundle.load(_asset))).load();
      _loaded = true;
    } catch (e) {
      debugPrint('Emoji font not loaded, using the system one: $e');
    }
  }
}
