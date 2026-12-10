import 'dart:typed_data';

/// Web keeps no avatar files; the browser caches the thumbnails itself.
class AvatarDiskCache {
  AvatarDiskCache._();

  static const maxBytes = 0;

  static Future<void> load() async {}

  static bool has(String key) => false;

  static Future<Uint8List?> read(String key) async => null;

  static Future<void> write(String key, Uint8List bytes) async {}

  static Future<void> clear() async {}

  static int get bytes => 0;
}
