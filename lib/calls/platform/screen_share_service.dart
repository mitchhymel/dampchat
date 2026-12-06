import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart' show Logs;

/// Android's foreground service for screen sharing. Android 14+ only lets
/// an app capture the screen while a `mediaProjection` foreground service
/// runs; it also shows the "dampchat is sharing your screen" notification.
/// Native side: android/app/src/main/kotlin/.../ScreenShareService.kt.
class ScreenShareService {
  static const _channel = MethodChannel('dampchat/screen_share');
  static bool _running = false;

  static Future<void> start() async {
    if (_running) return;
    try {
      await _channel.invokeMethod<void>('start');
      _running = true;
    } catch (e) {
      Logs().w('[Call] Could not start the screen share service', e);
    }
  }

  static Future<void> stop() async {
    if (!_running) return;
    _running = false;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (e) {
      Logs().w('[Call] Could not stop the screen share service', e);
    }
  }
}
