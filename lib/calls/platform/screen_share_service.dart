import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart' show Logs;

/// Native help for screen sharing.
///
/// Android: the foreground service. Android 14+ only lets an app capture
/// the screen while a `mediaProjection` foreground service runs; it also
/// shows the "dampchat is sharing your screen" notification. Native side:
/// android/app/src/main/kotlin/.../ScreenShareService.kt.
///
/// iOS: whether this build has the broadcast upload extension that does
/// the capturing ([iosAvailable]). Native side: ScreenShareChannel in
/// ios/Runner/AppDelegate.swift, extension in ios/BroadcastExtension/.
class ScreenShareService {
  static const _channel = MethodChannel('dampchat/screen_share');
  static bool _running = false;

  /// Whether this iOS build can share the screen: it has the broadcast
  /// extension and the App Group it shares with the app. Builds signed
  /// without the extension's provisioning profile, and sideloaded builds,
  /// don't. False until [loadIosSupport] has run.
  static bool iosAvailable = false;
  static bool _iosChecked = false;

  static Future<void> loadIosSupport() async {
    if (_iosChecked || kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      iosAvailable = await _channel.invokeMethod<bool>('available') ?? false;
      _iosChecked = true;
    } catch (e) {
      Logs().w('[Call] Could not check for the screen broadcast extension', e);
    }
  }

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
