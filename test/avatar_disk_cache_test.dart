import 'dart:io';
import 'dart:typed_data';

import 'package:dampchat/widgets/avatar_cache/avatar_disk_cache_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('avatar_cache_test');
    AvatarDiskCache.maxBytes = 16 * 1024 * 1024;
    await AvatarDiskCache.loadFrom(dir);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Uint8List bytes(int n, [int fill = 1]) =>
      Uint8List.fromList(List.filled(n, fill));

  test('saves, finds and reads a thumbnail', () async {
    expect(AvatarDiskCache.has('mxc://a/b@96'), isFalse);
    await AvatarDiskCache.write('mxc://a/b@96', bytes(100, 7));
    expect(AvatarDiskCache.has('mxc://a/b@96'), isTrue);
    expect(AvatarDiskCache.has('mxc://a/b@64'), isFalse);
    expect(await AvatarDiskCache.read('mxc://a/b@96'), bytes(100, 7));
    expect(AvatarDiskCache.bytes, 100);
  });

  test('finds saved thumbnails again after a restart', () async {
    await AvatarDiskCache.write('mxc://a/b@96', bytes(50));
    await AvatarDiskCache.loadFrom(dir);
    expect(AvatarDiskCache.has('mxc://a/b@96'), isTrue);
    expect(AvatarDiskCache.bytes, 50);
  });

  test('skips files that are too big', () async {
    await AvatarDiskCache.write(
      'mxc://a/big@96',
      bytes(AvatarDiskCache.maxFileBytes + 1),
    );
    expect(AvatarDiskCache.has('mxc://a/big@96'), isFalse);
    expect(AvatarDiskCache.bytes, 0);
  });

  test('drops the least recently shown past the cap', () async {
    AvatarDiskCache.maxBytes = 1000;
    for (var i = 0; i < 4; i++) {
      await AvatarDiskCache.write('mxc://a/$i@96', bytes(300));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // 1200 > 1000: trimmed back to <= 750, oldest first.
    expect(AvatarDiskCache.bytes, lessThanOrEqualTo(750));
    expect(AvatarDiskCache.has('mxc://a/0@96'), isFalse);
    expect(AvatarDiskCache.has('mxc://a/1@96'), isFalse);
    expect(AvatarDiskCache.has('mxc://a/3@96'), isTrue);
  });

  test('sign-out clears everything', () async {
    await AvatarDiskCache.write('mxc://a/b@96', bytes(10));
    await AvatarDiskCache.clear();
    expect(AvatarDiskCache.has('mxc://a/b@96'), isFalse);
    expect(AvatarDiskCache.bytes, 0);
    expect(await dir.list().isEmpty, isTrue);
  });
}
