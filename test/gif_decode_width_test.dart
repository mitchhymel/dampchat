import 'package:dampchat/media/gif_picker.dart';
import 'package:dampchat/media/gif_search.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
