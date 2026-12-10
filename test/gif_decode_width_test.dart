import 'package:dampchat/media/gif_picker.dart';
import 'package:dampchat/media/gif_search.dart';
import 'package:dampchat/settings/gif_provider_prefs.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GifFile f(int w, int h) =>
      GifFile(Uri.parse('https://example.com/a.webp'), w, h, 0);

  test('wide GIF decodes so its height covers the cell', () {
    expect(gifDecodeWidth(f(498, 280), const Size(200, 200)), 356);
  });

  test('tall GIF decodes to the cell width', () {
    expect(gifDecodeWidth(f(300, 600), const Size(150, 150)), 150);
  });

  test('already small or unknown size is left alone', () {
    expect(gifDecodeWidth(f(200, 150), const Size(300, 300)), isNull);
    expect(gifDecodeWidth(f(0, 0), const Size(300, 300)), isNull);
    expect(gifDecodeWidth(f(400, 400), Size.zero), isNull);
  });

  test('masonry puts each GIF in the shortest column', () {
    final m = gifMasonry([1, 2, 1, 0.25], 206, columns: 2, gap: 6);
    expect(m.cells[0], const Rect.fromLTWH(0, 0, 100, 100));
    expect(m.cells[1], const Rect.fromLTWH(106, 0, 100, 50));
    expect(m.cells[2], const Rect.fromLTWH(106, 56, 100, 100));
    // 1:4 is clamped to 1:2.
    expect(m.cells[3], const Rect.fromLTWH(0, 106, 100, 200));
    expect(m.height, 306);
  });

  testWidgets('hover-only cell shows the still until hovered', (t) async {
    final gif = PickerGif(
      slug: 'a',
      title: 'a',
      preview: f(200, 200),
      still: GifFile(Uri.parse('https://example.com/a.jpg'), 200, 200, 0),
      gif: f(400, 400),
    );
    String url() {
      final image = t.widget<Image>(find.byType(Image)).image;
      return switch (image) {
        ResizeImage(:final imageProvider) => imageProvider.toString(),
        _ => image.toString(),
      };
    }

    Widget cell(bool hoverOnly, {bool hovered = false}) => MaterialApp(
      theme: ThemeData.dark().copyWith(extensions: const [DampColors.dark]),
      home: Center(
        child: SizedBox.square(
          dimension: 100,
          child: GifGridCell(
            gif: gif,
            animate: true,
            onTap: () {},
            hoverOnly: hoverOnly,
            hovered: hovered,
          ),
        ),
      ),
    );
    await t.pumpWidget(cell(true));
    expect(url(), contains('a.jpg'));
    await t.pumpWidget(cell(true, hovered: true));
    expect(url(), contains('a.webp'));
    await t.pumpWidget(cell(false));
    expect(url(), contains('a.webp'));
  });

  test('hover-only on Windows unless Play all GIFs is on', () {
    final prefs = GifProviderPrefs.instance;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      prefs.playAllInPicker.value = false;
      expect(gifPickerAnimatesOnHoverOnly, isTrue);
      prefs.playAllInPicker.value = true;
      expect(gifPickerAnimatesOnHoverOnly, isFalse);
      prefs.playAllInPicker.value = false;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(gifPickerAnimatesOnHoverOnly, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      prefs.playAllInPicker.value = false;
    }
  });
}
