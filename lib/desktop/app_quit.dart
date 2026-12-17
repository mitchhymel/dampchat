import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../calls/room_call.dart';

/// Tidies up before the app really quits (the window's close button with
/// close to tray off, Quit in the tray menu, or an update restarting it).
///
/// On Windows the window asks first (dampchat/app `prepareToQuit`, see
/// FlutterWindow::AskDartToQuit) and closes once this answers, or after 5 s.
/// Destroying the engine while a call is still connected tears flutter_webrtc
/// down under live peer connections, which aborts inside libwebrtc; it also
/// leaves us showing as "in the call" to everyone else on homeservers without
/// delayed events. So any call is left properly first.
abstract final class AppQuit {
  static const _channel = MethodChannel('dampchat/app');

  /// How long leaving a call may take before quitting goes ahead anyway.
  static const leaveTimeout = Duration(seconds: 3);

  /// Answers the window's `prepareToQuit`. Called once at startup.
  static void start() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'prepareToQuit') {
        await prepare();
        return null;
      }
      throw MissingPluginException();
    });
  }

  /// Leaves the active call, if any. Never throws, never takes much longer
  /// than [leaveTimeout].
  static Future<void> prepare() async {
    final call = RoomCall.active.value;
    if (call == null) return;
    Logs().i('[Call] Leaving the call before quitting');
    try {
      await call.leave().timeout(leaveTimeout);
    } catch (e, s) {
      Logs().w('[Call] Could not leave the call before quitting', e, s);
    }
  }
}
