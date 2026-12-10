import 'package:dampchat/media/gif_picker.dart';
import 'package:dampchat/media/gif_search.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GifFile f(int w, int h) =>
      GifFile(Uri.parse('https://example.com/a.webp'), w, h, 0);

  test('wide GIF decodes so its height covers the cell', () {
    expect(gifDecodeWidth(f(498, 280), 200), 356);
  });

  test('tall GIF decodes to the cell width', () {
    expect(gifDecodeWidth(f(300, 600), 150), 150);
  });

  test('already small or unknown size is left alone', () {
    expect(gifDecodeWidth(f(200, 150), 300), isNull);
    expect(gifDecodeWidth(f(0, 0), 300), isNull);
    expect(gifDecodeWidth(f(400, 400), 0), isNull);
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
}
