import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart' show Logs;

import '../call_prefs.dart';
import '../room_call.dart';

/// Lets a headset's mute button (or tap gesture) mute you in the call, and
/// keeps the headset's own mute state in step when you mute in the app.
///
/// Headsets don't send one standard "mute" signal, so each platform listens
/// where its system reports one:
///
/// - Windows (windows/runner/headset_mute.cpp): the mute switch of the
///   microphone the call records from. Bluetooth hands-free headsets
///   (AT+VGM) and USB headsets with a mute button flip it.
/// - Android (HeadsetMute.kt): the system microphone mute (KEYCODE_MUTE,
///   some headsets and LE Audio), plus headset buttons that arrive as media
///   keys (hook / play-pause) while the call is on.
/// - iOS 17+ (HeadsetMuteChannel in AppDelegate.swift): AVAudioApplication's
///   input mute, which AirPods and Beats mute gestures use.
///
/// While a call is connected the system mute follows the app's mute both
/// ways, so one press on the headset always flips the call. When the call
/// ends the system mute is put back the way the call found it.
class HeadsetMute {
  HeadsetMute._();
  static final instance = HeadsetMute._();

  static const _channel = MethodChannel('dampchat/headset_mute');

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  RoomCall? _session;

  /// What the native side was last told: null when not watching.
  bool? _sentMuted;
  bool _started = false;

  void start() {
    if (_started || !supported) return;
    _started = true;
    _channel.setMethodCallHandler(_onCall);
    RoomCall.active.addListener(_onActive);
    CallPrefs.headsetMute.addListener(_sync);
    _onActive();
  }

  void _onActive() {
    final next = RoomCall.active.value;
    if (identical(next, _session)) return;
    _session?.removeListener(_sync);
    _session = next;
    next?.addListener(_sync);
    _sync();
  }

  /// Starts, updates or stops the native watcher, sending only changes
  /// (the call notifies listeners many times a second).
  void _sync() {
    final s = _session;
    final watching =
        s != null &&
        s.phase == CallPhase.connected &&
        CallPrefs.headsetMute.value;
    if (!watching) {
      if (_sentMuted != null) {
        _sentMuted = null;
        _invoke('stop');
      }
      return;
    }
    final muted = !s.micEnabled;
    if (muted == _sentMuted) return;
    final first = _sentMuted == null;
    _sentMuted = muted;
    _invoke(first ? 'start' : 'setMuted', {'muted': muted});
  }

  Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Older native side (e.g. a hot restart onto an old build).
    } catch (e) {
      Logs().w('[Call] Headset mute $method failed', e);
    }
  }

  Future<Object?> _onCall(MethodCall call) async {
    final s = _session;
    if (s == null || s.phase != CallPhase.connected) return null;
    final args = call.arguments;
    final source = args is Map ? args['source'] as String? : null;
    switch (call.method) {
      case 'muted':
        final muted = (args as Map)['muted'] as bool;
        Logs().i('[Call] Headset ${muted ? 'muted' : 'unmuted'} ($source)');
        // Already that way: the press only caught the system up.
        _sentMuted = muted;
        if (s.micEnabled == muted) await s.setMic(!muted);
      case 'toggle':
        Logs().i('[Call] Headset button toggled mute ($source)');
        await s.setMic(!s.micEnabled);
    }
    return null;
  }
}
