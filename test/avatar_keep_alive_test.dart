import 'dart:typed_data';

import 'package:dampchat/widgets/avatar_keep_alive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// A 1x1 transparent PNG.
final _png = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

void main() {
  tearDown(AvatarKeepAlive.clear);

  test('drops the least recently shown avatars past the budget', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const mb = 1024 * 1024;
    for (var i = 0; i < 4; i++) {
      AvatarKeepAlive.hold(
        'k$i',
        MemoryImage(Uint8List.fromList([..._png, i])),
        ImageConfiguration.empty,
        16 * mb,
      );
      // Showing k0 again keeps it ahead of k1.
      if (i == 2) {
        AvatarKeepAlive.hold(
          'k0',
          MemoryImage(_png),
          ImageConfiguration.empty,
          16 * mb,
        );
      }
    }
    expect(AvatarKeepAlive.isHeld('k0'), isTrue);
    expect(AvatarKeepAlive.isHeld('k1'), isFalse);
    expect(AvatarKeepAlive.isHeld('k2'), isTrue);
    expect(AvatarKeepAlive.isHeld('k3'), isTrue);
  });

  test('a held image stays live after the cache is cleared', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final provider = MemoryImage(_png);
    final key = await provider.obtainKey(ImageConfiguration.empty);
    AvatarKeepAlive.hold('a', provider, ImageConfiguration.empty, 4);
    imageCache.clear();
    expect(imageCache.statusForKey(key).live, isTrue);
    AvatarKeepAlive.clear();
    expect(imageCache.statusForKey(key).live, isFalse);
  });
}
