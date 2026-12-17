import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:matrix/matrix.dart';
import 'package:web/web.dart' as web;

/// Plays a notification sound once through an <audio> element. Only one
/// plays at a time: starting another stops the last.
class SoundPlayer {
  SoundPlayer._();

  static web.HTMLAudioElement? _current;

  /// Plays the bundled asset at [assetPath] (`assets/sounds/x.wav`) at
  /// [volume] (0 to 1).
  static Future<void> playAsset(String assetPath, {double volume = 1}) =>
      _play(ui_web.assetManager.getAssetUrl(assetPath), volume: volume);

  /// Plays the uploaded sound, kept as a data: URL.
  static Future<void> playFile(String dataUrl) => _play(dataUrl);

  static Future<void> _play(String url, {double volume = 1}) async {
    await stop();
    final audio = web.HTMLAudioElement()
      ..src = url
      ..volume = volume.clamp(0, 1);
    _current = audio;
    try {
      // Browsers refuse to play before the user has interacted with the
      // page; that's fine, the notification still shows.
      await audio.play().toDart;
    } catch (e) {
      Logs().v('Could not play notification sound: $e');
    }
  }

  static Future<void> stop() async {
    _current?.pause();
    _current = null;
  }
}
