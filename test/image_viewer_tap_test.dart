import 'package:dampchat/media/image_viewer_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a wide image leaves black bars above and below', () {
    // 2:1 image in a 1000x1000 viewer: shown 1000x500, from y 250 to 750.
    const image = Size(2000, 1000);
    const viewport = Size(1000, 1000);
    expect(isOnFittedImage(image, viewport, const Offset(500, 500)), isTrue);
    expect(isOnFittedImage(image, viewport, const Offset(500, 260)), isTrue);
    expect(isOnFittedImage(image, viewport, const Offset(500, 100)), isFalse);
    expect(isOnFittedImage(image, viewport, const Offset(500, 900)), isFalse);
  });

  test('a tall image leaves black bars at the sides', () {
    const image = Size(500, 1000);
    const viewport = Size(1600, 900);
    // Shown 450x900, from x 575 to 1025.
    expect(isOnFittedImage(image, viewport, const Offset(800, 450)), isTrue);
    expect(isOnFittedImage(image, viewport, const Offset(300, 450)), isFalse);
    expect(isOnFittedImage(image, viewport, const Offset(1300, 450)), isFalse);
  });
}
