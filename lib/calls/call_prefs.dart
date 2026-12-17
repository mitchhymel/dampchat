import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:shared_preferences/shared_preferences.dart';

/// This device's voice and video settings (Settings › Voice & video), kept
/// per device because cameras and microphones differ between devices.
///
/// Device ids are the WebRTC `deviceId`s from `enumerateDevices`; null means
/// the system default.
class CallPrefs {
  CallPrefs._();

  static const _camera = 'calls.cameraId';
  static const _mic = 'calls.micId';
  static const _speaker = 'calls.speakerId';
  static const _speakerphone = 'calls.speakerphone';
  static const _noiseSuppression = 'calls.noiseSuppression';
  static const _echoCancellation = 'calls.echoCancellation';
  static const _autoGain = 'calls.autoGain';
  static const _pip = 'calls.pip';
  static const _reactionSounds = 'calls.reactionSounds';
  static const _reactionVolume = 'calls.reactionVolume';
  static const _headsetMute = 'calls.headsetMute';

  static final cameraId = ValueNotifier<String?>(null);
  static final micId = ValueNotifier<String?>(null);
  static final speakerId = ValueNotifier<String?>(null);

  /// Phones: calls start on the loudspeaker (true) or the earpiece, like a
  /// phone call (false). A headset always wins.
  static final speakerphone = ValueNotifier<bool>(true);

  static final noiseSuppression = ValueNotifier<bool>(true);
  static final echoCancellation = ValueNotifier<bool>(true);
  static final autoGain = ValueNotifier<bool>(true);

  /// Show the floating call window when leaving the call screen.
  static final pip = ValueNotifier<bool>(true);

  /// Play a sound for reactions and raised hands in calls.
  static final reactionSounds = ValueNotifier<bool>(true);

  /// How loud those sounds play, 0 to 1.
  static final reactionVolume = ValueNotifier<double>(1);

  /// A headset's mute button mutes you in calls, and muting in the app
  /// mutes the headset too (lib/calls/platform/headset_mute.dart).
  static final headsetMute = ValueNotifier<bool>(true);

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    cameraId.value = p.getString(_camera);
    micId.value = p.getString(_mic);
    speakerId.value = p.getString(_speaker);
    speakerphone.value = p.getBool(_speakerphone) ?? true;
    noiseSuppression.value = p.getBool(_noiseSuppression) ?? true;
    echoCancellation.value = p.getBool(_echoCancellation) ?? true;
    autoGain.value = p.getBool(_autoGain) ?? true;
    pip.value = p.getBool(_pip) ?? true;
    reactionSounds.value = p.getBool(_reactionSounds) ?? true;
    reactionVolume.value = (p.getDouble(_reactionVolume) ?? 1).clamp(0, 1);
    headsetMute.value = p.getBool(_headsetMute) ?? true;
  }

  static Future<void> _setString(
    String key,
    ValueNotifier<String?> n,
    String? v,
  ) async {
    n.value = v;
    final p = await SharedPreferences.getInstance();
    if (v == null) {
      await p.remove(key);
    } else {
      await p.setString(key, v);
    }
  }

  static Future<void> _setBool(
    String key,
    ValueNotifier<bool> n,
    bool v,
  ) async {
    n.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(key, v);
  }

  static Future<void> setCamera(String? id) =>
      _setString(_camera, cameraId, id);
  static Future<void> setMic(String? id) => _setString(_mic, micId, id);
  static Future<void> setSpeaker(String? id) =>
      _setString(_speaker, speakerId, id);
  static Future<void> setSpeakerphone(bool v) =>
      _setBool(_speakerphone, speakerphone, v);
  static Future<void> setNoiseSuppression(bool v) =>
      _setBool(_noiseSuppression, noiseSuppression, v);
  static Future<void> setEchoCancellation(bool v) =>
      _setBool(_echoCancellation, echoCancellation, v);
  static Future<void> setAutoGain(bool v) => _setBool(_autoGain, autoGain, v);
  static Future<void> setPip(bool v) => _setBool(_pip, pip, v);
  static Future<void> setReactionSounds(bool v) =>
      _setBool(_reactionSounds, reactionSounds, v);
  static Future<void> setHeadsetMute(bool v) =>
      _setBool(_headsetMute, headsetMute, v);

  /// Sets the reaction sound volume right away; [save] stores it (call it
  /// once a slider is let go, not on every step).
  static Future<void> setReactionVolume(double v, {bool save = true}) async {
    reactionVolume.value = v.clamp(0, 1);
    if (!save) return;
    final p = await SharedPreferences.getInstance();
    await p.setDouble(_reactionVolume, reactionVolume.value);
  }

  /// Phones route audio between earpiece and loudspeaker; computers and
  /// browsers pick an output device instead.
  static bool get isPhone =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Whether a microphone can be picked in the app. Phones route the
  /// microphone with the output (headset or built in).
  static bool get canPickMic => !isPhone;

  /// Whether an output device can be picked in the app (not iOS or
  /// browsers, where the system decides).
  static bool get canPickSpeaker =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  static lk.CameraCaptureOptions cameraOptions({
    lk.CameraPosition position = lk.CameraPosition.front,
  }) => lk.CameraCaptureOptions(
    // Phones switch between front and back; a chosen device only applies
    // to computers.
    deviceId: isPhone ? null : cameraId.value,
    cameraPosition: position,
    params: lk.VideoParametersPresets.h720_169,
  );

  static lk.AudioCaptureOptions audioOptions() => lk.AudioCaptureOptions(
    deviceId: canPickMic ? micId.value : null,
    noiseSuppression: noiseSuppression.value,
    echoCancellation: echoCancellation.value,
    autoGainControl: autoGain.value,
  );

  /// Applies the chosen output device (computers) or the speakerphone
  /// choice (phones) before or during a call.
  static Future<void> applyOutput({bool? speakerphoneOn}) async {
    try {
      if (isPhone) {
        await lk.AudioManager.instance.setSpeakerOutputPreferred(
          speakerphoneOn ?? speakerphone.value,
        );
      } else if (canPickSpeaker && speakerId.value != null) {
        final outputs = await lk.Hardware.instance.audioOutputs();
        final device = outputs
            .where((d) => d.deviceId == speakerId.value)
            .firstOrNull;
        if (device != null) {
          await lk.Hardware.instance.selectAudioOutput(device);
        }
      }
    } catch (e) {
      debugPrint('[Call] Could not set the audio output: $e');
    }
  }
}
