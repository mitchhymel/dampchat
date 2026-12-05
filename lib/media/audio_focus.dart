import 'package:flutter/foundation.dart';

/// Makes sure only one inline audio clip (an audio message or a music link
/// preview) plays at a time, anywhere in the app. Starting one pauses the
/// other.
class AudioFocus {
  AudioFocus._();

  static Object? _owner;
  static VoidCallback? _pause;

  /// Makes [owner] the one playing clip, calling the previous owner's
  /// pause callback.
  static void claim(Object owner, VoidCallback pause) {
    if (identical(_owner, owner)) {
      _pause = pause;
      return;
    }
    final previous = _pause;
    _owner = owner;
    _pause = pause;
    previous?.call();
  }

  /// Whether [owner] is the clip playing now.
  static bool holds(Object owner) => identical(_owner, owner);

  /// Gives up focus if [owner] has it (it paused, finished or went away).
  static void release(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _pause = null;
  }
}
