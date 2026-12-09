import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' show Logs;

import 'call_page.dart';
import 'call_pip.dart';
import 'room_call.dart';

/// The system's "you're in a call" notification on Android and iOS, with
/// Mute/Unmute and Leave buttons; tapping it opens the call screen.
///
/// - Android: android/app/src/main/kotlin/.../CallService.kt, a foreground
///   service that also keeps the microphone and camera running while the
///   app is in the background. Shown for the whole call.
/// - iOS: CallNotificationChannel in ios/Runner/AppDelegate.swift, posted
///   while the app is in the background.
///
/// Also shows why a call ended when the call screen isn't open (the
/// floating call window was showing).
class CallNotification {
  CallNotification._();
  static final instance = CallNotification._();

  static const _channel = MethodChannel('dampchat/call_notification');

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  GlobalKey<NavigatorState>? _navigator;
  RoomCall? _session;
  String? _shown;
  bool _started = false;

  void start(GlobalKey<NavigatorState> navigator) {
    _navigator = navigator;
    if (_started) return;
    _started = true;
    RoomCall.active.addListener(_onActive);
    if (supported) {
      _channel.setMethodCallHandler(_onCall);
      // Opened by tapping the notification while the app wasn't ready.
      _channel
          .invokeMethod<String>('takeLaunchAction')
          .then((a) => a == null ? null : _handle(a))
          .catchError((_) => null);
    }
  }

  void _onActive() {
    final next = RoomCall.active.value;
    if (identical(next, _session)) return;
    _session?.removeListener(_sync);
    _session = next;
    next?.addListener(_sync);
    _sync();
  }

  /// Puts the notification up, updates it, or takes it down, sending only
  /// real changes (the call notifies listeners many times a second).
  void _sync() {
    final s = _session;
    if (s == null || s.phase == CallPhase.ended) {
      if (s != null) _showEndedReason(s);
      _session?.removeListener(_sync);
      _session = null;
      if (_shown != null) {
        _shown = null;
        if (supported) _invoke('hide');
      }
      return;
    }
    if (!supported) return;
    final title = 'Call in ${s.room.getLocalizedDisplayname()}';
    final status = s.phase == CallPhase.connecting
        ? 'Connecting…'
        : s.reconnecting
        ? 'Reconnecting…'
        : null;
    final muted = !s.micEnabled;
    final key = '$title|$muted|$status';
    if (key == _shown) return;
    _shown = key;
    _invoke('show', {'title': title, 'muted': muted, 'status': status});
  }

  void _showEndedReason(RoomCall s) {
    final reason = s.endedReason;
    // The call screen shows it itself when it's open.
    if (reason == null || CallRouteObserver.instance.callShowing.value) return;
    final context = _navigator?.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(reason)));
  }

  Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (e) {
      Logs().w('[Call] Call notification $method failed', e);
    }
  }

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'action') await _handle(call.arguments as String);
    return null;
  }

  Future<void> _handle(String action) async {
    final s = RoomCall.active.value;
    if (s == null) {
      // A stale notification: the call is gone.
      if (supported) await _invoke('hide');
      return;
    }
    switch (action) {
      case 'mute':
        await s.setMic(false);
      case 'unmute':
        await s.setMic(true);
      case 'leave':
        await s.leave();
      case 'open':
        if (CallRouteObserver.instance.callShowing.value) return;
        await _navigator?.currentState?.push(CallPage.route(s));
    }
  }
}
