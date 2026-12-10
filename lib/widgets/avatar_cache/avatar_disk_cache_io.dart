import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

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

  /// Most the folder may hold (16 MB). When a write goes over, the least
  /// recently shown files are deleted until it's back under three
  /// quarters of that. Settable for tests.
  @visibleForTesting
  static int maxBytes = 16 * 1024 * 1024;

  /// Thumbnails bigger than this aren't kept (some servers send the
  /// original picture, say an animated GIF, instead of a thumbnail).
  static const maxFileBytes = 256 * 1024;

  static Directory? _dir;

  /// File name -> (size, last shown). Kept in memory so [has] is
  /// synchronous and an avatar can be drawn on its first build.
  static final _index = <String, ({int size, DateTime used})>{};
  static var _total = 0;
  static Future<void>? _loading;

  /// Lists the folder and trims it if needed. Call once at startup.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final base = await getApplicationSupportDirectory();
      await _open(
        Directory('${base.path}${Platform.pathSeparator}avatar_cache'),
      );
    } catch (e) {
      debugPrint('Avatar cache unavailable: $e');
      _dir = null;
    }
  }

  static Future<void> _open(Directory dir) async {
    await dir.create(recursive: true);
    await for (final f in dir.list()) {
      if (f is! File) continue;
      try {
        final name = f.uri.pathSegments.last;
        if (name.endsWith('.tmp')) {
          await f.delete();
          continue;
        }
        final stat = await f.stat();
        _index[name] = (size: stat.size, used: stat.modified);
        _total += stat.size;
      } catch (_) {}
    }
    _dir = dir;
    _trim();
  }

  /// Uses [dir] instead of the app's folder. For tests.
  @visibleForTesting
  static Future<void> loadFrom(Directory dir) {
    _dir = null;
    _index.clear();
    _total = 0;
    return _loading = _open(dir);
  }

  static String _name(String key) =>
      sha1.convert(utf8.encode(key)).toString();

  static File? _file(String name) {
    final dir = _dir;
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  /// Whether a thumbnail for [key] is on disk.
  static bool has(String key) => _index.containsKey(_name(key));

  /// The bytes saved for [key], or null.
  static Future<Uint8List?> read(String key) async {
    final name = _name(key);
    if (!_index.containsKey(name)) return null;
    final file = _file(name);
    if (file == null) return null;
    try {
      final bytes = await file.readAsBytes();
      final now = DateTime.now();
      final old = _index[name];
      if (old != null) {
        _index[name] = (size: old.size, used: now);
        // Mark it recently shown so trimming keeps it, but only bother
        // the disk about it once a day.
        if (now.difference(old.used) > const Duration(days: 1)) {
          unawaited(file.setLastModified(now).catchError((_) {}));
        }
      }
      return bytes;
    } catch (_) {
      _forget(name);
      return null;
    }
  }

  /// Saves the thumbnail [bytes] for [key], then trims the folder.
  static Future<void> write(String key, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxFileBytes) return;
    final name = _name(key);
    final file = _file(name);
    if (file == null || _index.containsKey(name)) return;
    try {
      // Write beside it, then rename, so a crash never leaves half a file.
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes);
      await tmp.rename(file.path);
      _index[name] = (size: bytes.length, used: DateTime.now());
      _total += bytes.length;
      _trim();
    } catch (_) {}
  }

  static void _forget(String name) {
    final entry = _index.remove(name);
    if (entry != null) _total -= entry.size;
  }

  static void _trim() {
    if (_total <= maxBytes) return;
    final oldestFirst = _index.entries.toList()
      ..sort((a, b) => a.value.used.compareTo(b.value.used));
    for (final e in oldestFirst) {
      if (_total <= maxBytes * 3 ~/ 4) break;
      _forget(e.key);
      final file = _file(e.key);
      if (file != null) unawaited(file.delete().then((_) {}, onError: (_) {}));
    }
  }

  /// Deletes every saved thumbnail (on sign-out).
  static Future<void> clear() async {
    _index.clear();
    _total = 0;
    final dir = _dir;
    if (dir == null) return;
    try {
      await for (final f in dir.list()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Bytes on disk right now.
  static int get bytes => _total;
}
