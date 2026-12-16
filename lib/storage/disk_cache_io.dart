import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Downloaded files kept in a folder of the app's support directory, so
/// they show without the network after a restart.
///
/// Meant for Matrix media, whose content never changes for a given
/// mxc:// URI, so a file never goes stale. Files are named by a hash of
/// their key. The folder is capped at [maxBytes]: when a write goes over,
/// the least recently used files are deleted until it's back under three
/// quarters of that. Listeners hear when [bytes] or [count] change.
class DiskCache extends ChangeNotifier {
  /// Folder name under the app's support directory.
  final String folder;

  /// Most the folder may hold. Settable for tests.
  int maxBytes;

  /// Files bigger than this aren't kept.
  final int maxFileBytes;

  DiskCache(this.folder, {required this.maxBytes, required this.maxFileBytes});

  /// Whether this platform keeps files at all (false on web).
  static const supported = true;

  Directory? _dir;

  /// File name -> (size, last used). Kept in memory so [has] is
  /// synchronous.
  final _index = <String, ({int size, DateTime used})>{};
  var _total = 0;
  Future<void>? _loading;

  /// Lists the folder and trims it if needed. Safe to call more than once.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final base = await getApplicationSupportDirectory();
      await _open(Directory('${base.path}${Platform.pathSeparator}$folder'));
    } catch (e) {
      debugPrint('$folder unavailable: $e');
      _dir = null;
    }
  }

  Future<void> _open(Directory dir) async {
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
    notifyListeners();
  }

  /// Uses [dir] instead of the app's folder. For tests.
  Future<void> loadFrom(Directory dir) {
    _dir = null;
    _index.clear();
    _total = 0;
    return _loading = _open(dir);
  }

  static String _name(String key) => sha1.convert(utf8.encode(key)).toString();

  File? _file(String name) {
    final dir = _dir;
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  /// Whether a file for [key] is on disk.
  bool has(String key) => _index.containsKey(_name(key));

  /// The bytes saved for [key], or null.
  Future<Uint8List?> read(String key) async {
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
        // Mark it recently used so trimming keeps it, but only bother the
        // disk about it once a day.
        if (now.difference(old.used) > const Duration(days: 1)) {
          unawaited(file.setLastModified(now).catchError((_) {}));
        }
      }
      return bytes;
    } catch (_) {
      _forget(name);
      notifyListeners();
      return null;
    }
  }

  /// Saves [bytes] for [key], then trims the folder.
  Future<void> write(String key, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxFileBytes) return;
    final name = _name(key);
    final file = _file(name);
    if (file == null || _index.containsKey(name)) return;
    try {
      // Write beside it, then rename, so a crash never leaves half a file.
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes);
      await tmp.rename(file.path);
      if (_index.containsKey(name)) return;
      _index[name] = (size: bytes.length, used: DateTime.now());
      _total += bytes.length;
      _trim();
      notifyListeners();
    } catch (_) {}
  }

  void _forget(String name) {
    final entry = _index.remove(name);
    if (entry != null) _total -= entry.size;
  }

  void _trim() {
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

  /// Deletes every saved file.
  Future<void> clear() async {
    _index.clear();
    _total = 0;
    notifyListeners();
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
  int get bytes => _total;

  /// Files on disk right now.
  int get count => _index.length;
}
