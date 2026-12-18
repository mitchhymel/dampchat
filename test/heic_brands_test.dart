import 'dart:typed_data';

import 'package:dampchat/media/platform/heic_brands.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _ftyp(String major, [List<String> compatible = const []]) {
  final brands = [major, '\x00\x00\x00\x00', ...compatible];
  final size = 8 + brands.length * 4;
  return Uint8List.fromList([
    0, 0, 0, size,
    ...'ftyp'.codeUnits,
    for (final b in brands) ...b.codeUnits,
    0, 0, 0, 8, ...'meta'.codeUnits,
  ]);
}

void main() {
  test('iPhone HEIC photos are HEIF', () {
    expect(isHeif(_ftyp('heic', ['mif1', 'heic'])), isTrue);
    expect(isHeif(_ftyp('mif1', ['heic'])), isTrue);
    expect(isHeif(_ftyp('heix')), isTrue);
  });

  test('AVIF, MP4 and other images are not', () {
    expect(isHeif(_ftyp('avif', ['mif1', 'miaf'])), isFalse);
    expect(isHeif(_ftyp('mif1', ['avif'])), isFalse);
    expect(isHeif(_ftyp('isom', ['mp41'])), isFalse);
    expect(
      isHeif(Uint8List.fromList([0x89, ...'PNG\r\n\x1a\n'.codeUnits, ...List.filled(12, 0)])),
      isFalse,
    );
    expect(isHeif(Uint8List(4)), isFalse);
  });
}
