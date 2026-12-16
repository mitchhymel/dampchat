import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../storage/disk_cache_io.dart';

/// Avatar thumbnails kept on disk, so icons show on the first frames after
/// a cold start instead of waiting for the homeserver.
///
/// Only small thumbnails go here (a few KB each), the whole folder is
/// capped at [maxBytes], and the least recently shown files go first.
/// Avatars are public, unencrypted media, and Matrix content never
/// changes for a given mxc:// URI, so a file never goes stale: a new
/// avatar has a new URI. Signing out deletes the folder.
class AvatarDiskCache {
  AvatarDiskCache._();

  static final _cache = DiskCache(
    'avatar_cache',
    maxBytes: 16 * 1024 * 1024,
    maxFileBytes: maxFileBytes,
  );

  /// Most the folder may hold (16 MB). Settable for tests.
  static int get maxBytes => _cache.maxBytes;
  @visibleForTesting
  static set maxBytes(int v) => _cache.maxBytes = v;

  /// Thumbnails bigger than this aren't kept (some servers send the
  /// original picture, say an animated GIF, instead of a thumbnail).
  static const maxFileBytes = 256 * 1024;

  /// Lists the folder and trims it if needed. Call once at startup.
  static Future<void> load() => _cache.load();

  /// Uses [dir] instead of the app's folder. For tests.
  @visibleForTesting
  static Future<void> loadFrom(Directory dir) => _cache.loadFrom(dir);

  /// Whether a thumbnail for [key] is on disk.
  static bool has(String key) => _cache.has(key);

  /// The bytes saved for [key], or null.
  static Future<Uint8List?> read(String key) => _cache.read(key);

  /// Saves the thumbnail [bytes] for [key], then trims the folder.
  static Future<void> write(String key, Uint8List bytes) =>
      _cache.write(key, bytes);

  /// Deletes every saved thumbnail (on sign-out).
  static Future<void> clear() => _cache.clear();

  /// Bytes on disk right now.
  static int get bytes => _cache.bytes;
}
