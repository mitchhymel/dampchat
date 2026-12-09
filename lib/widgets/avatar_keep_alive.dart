import 'package:material_ui/material_ui.dart';

/// Keeps recently shown avatars decoded in memory.
///
/// Flutter's image cache is shared with chat images and GIFs, which are far
/// bigger, so opening a busy room can push every avatar out of it. Holding
/// a listener on an avatar's image stream keeps it "live", and the image
/// cache always hands out live images without loading them again.
class AvatarKeepAlive {
  AvatarKeepAlive._();

  /// Rough budget for decoded avatar pixels held here.
  static const _maxBytes = 48 * 1024 * 1024;

  static final _entries =
      <String, ({ImageStream stream, ImageStreamListener l, int bytes})>{};
  static var _total = 0;

  /// Keeps [provider]'s image (about [bytes] decoded) in memory under
  /// [key], dropping the least recently shown avatars past the budget.
  static void hold(
    String key,
    ImageProvider provider,
    ImageConfiguration config,
    int bytes,
  ) {
    final hit = _entries.remove(key);
    if (hit != null) {
      // Re-insert to mark as most recently used.
      _entries[key] = hit;
      return;
    }
    final stream = provider.resolve(config);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, _) {},
      onError: (_, _) {
        // Let a later build try again.
        final entry = _entries[key];
        if (entry != null && identical(entry.l, listener)) _drop(key);
      },
    );
    stream.addListener(listener);
    _entries[key] = (stream: stream, l: listener, bytes: bytes);
    _total += bytes;
    while (_total > _maxBytes && _entries.length > 1) {
      _drop(_entries.keys.first);
    }
  }

  static void _drop(String key) {
    final entry = _entries.remove(key);
    if (entry == null) return;
    _total -= entry.bytes;
    entry.stream.removeListener(entry.l);
  }

  /// Whether [key] is being held. For tests.
  @visibleForTesting
  static bool isHeld(String key) => _entries.containsKey(key);

  /// Lets go of every avatar. For tests.
  @visibleForTesting
  static void clear() {
    for (final key in _entries.keys.toList()) {
      _drop(key);
    }
  }
}
