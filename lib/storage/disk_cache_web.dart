import 'package:flutter/foundation.dart';

/// Web keeps no files; the browser caches downloads itself.
class DiskCache extends ChangeNotifier {
  final String folder;
  int maxBytes;
  final int maxFileBytes;

  DiskCache(this.folder, {required this.maxBytes, required this.maxFileBytes});

  static const supported = false;

  Future<void> load() async {}

  bool has(String key) => false;

  Future<Uint8List?> read(String key) async => null;

  Future<void> write(String key, Uint8List bytes) async {}

  Future<void> clear() async {}

  int get bytes => 0;

  int get count => 0;
}
