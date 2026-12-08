import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bundled Noto Color Emoji (Google, SIL Open Font License, see
/// assets/fonts/NotoColorEmoji-OFL.txt), so every emoji up to Unicode 16
/// draws the same everywhere instead of as an empty box.
///
/// Windows' Segoe UI Emoji stops at Unicode 13 and has no flags, older
/// Android phones and Linux desktops lag too. The file uses CBDT bitmaps,
/// which Skia draws through DirectWrite (Windows) and FreeType (Android,
/// Linux). Apple's CoreText can't draw CBDT, and Apple Color Emoji is
/// already complete, so iOS/macOS keep the system font. Web skips it too:
/// CanvasKit already falls back to Noto Color Emoji from Google Fonts,
/// loading only the pieces it needs instead of this 11 MB file.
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
