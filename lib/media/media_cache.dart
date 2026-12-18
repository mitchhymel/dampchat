import 'package:matrix/matrix.dart';

import 'platform/heic.dart';

/// Keeps recently downloaded (and, in encrypted rooms, decrypted)
/// attachments in memory so scrolling back over a message or opening the
/// viewer doesn't fetch and decrypt the same file again.
///
/// The SDK also stores small files in its database, so a cache miss here is
/// often still a local read rather than a network request.
class MediaCache {
  MediaCache._();

  /// Rough budget for decoded attachment bytes held in memory.
  static const _maxBytes = 120 * 1024 * 1024;

  static final _entries = <String, Future<MatrixFile>>{};
  static final _sizes = <String, int>{};
  static var _total = 0;

  /// Downloads and decrypts [event]'s attachment, or its thumbnail when
  /// [thumbnail] is true. Concurrent calls for the same file share one
  /// request.
  static Future<MatrixFile> load(Event event, {bool thumbnail = false}) {
    final key = '${event.room.id}|${event.eventId}|${thumbnail ? 't' : 'f'}';
    final hit = _entries.remove(key);
    if (hit != null) {
      // Re-insert to mark as most recently used.
      _entries[key] = hit;
      return hit;
    }
    final future = event.downloadAndDecryptAttachment(getThumbnail: thumbnail);
    _entries[key] = future;
    future.then(
      (file) {
        if (!_entries.containsKey(key)) return;
        _sizes[key] = file.bytes.length;
        _total += file.bytes.length;
        _evict();
      },
      onError: (_) {
        // Don't cache failures, so a retry can succeed.
        _entries.remove(key);
      },
    );
    return future;
  }

  /// Like [load], for showing the file as a picture: HEIC/HEIF photos
  /// (what iPhones send) come back as PNG on platforms whose Flutter can't
  /// decode HEIC (Windows, Linux). Use [load] to save or copy the original
  /// file.
  static Future<MatrixFile> loadImage(Event event, {bool thumbnail = false}) {
    final key = '${event.room.id}|${event.eventId}|${thumbnail ? 't' : 'f'}|png';
    final hit = _entries.remove(key);
    if (hit != null) {
      _entries[key] = hit;
      return hit;
    }
    return load(event, thumbnail: thumbnail).then((file) async {
      if (!needsHeicConversion(file.bytes)) return file;
      final converted = _entries.remove(key);
      if (converted != null) {
        _entries[key] = converted;
        return converted;
      }
      final future = heicToPng(file.bytes).then(
        (png) => MatrixFile(
          bytes: png,
          name: _pngName(file.name),
          mimeType: 'image/png',
        ),
      );
      _entries[key] = future;
      future.then(
        (png) {
          if (!_entries.containsKey(key)) return;
          _sizes[key] = png.bytes.length;
          _total += png.bytes.length;
          _evict();
        },
        onError: (_) => _entries.remove(key),
      );
      return future;
    });
  }

  static String _pngName(String name) {
    final dot = name.lastIndexOf('.');
    return '${dot > 0 ? name.substring(0, dot) : name}.png';
  }

  static void _evict() {
    while (_total > _maxBytes && _entries.length > 1) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest);
      _total -= _sizes.remove(oldest) ?? 0;
    }
  }
}
