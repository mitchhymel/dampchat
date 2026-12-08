import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

/// Plays a notification sound once. Only one plays at a time: starting
/// another stops the last.
class SoundPlayer {
  SoundPlayer._();

  static VideoPlayerController? _current;
  static Timer? _cleanup;

  /// Plays the bundled asset at [assetPath] (`assets/sounds/x.wav`).
  static Future<void> playAsset(String assetPath) {
    if (_usesAssetFiles) {
      return _play(() => _controllerForFile(_assetFile(assetPath)));
    }
    return _play(
      () => VideoPlayerController.asset(
        assetPath,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      ),
    );
  }

  /// Plays a sound file the user uploaded.
  static Future<void> playFile(String path) =>
      _play(() => _controllerForFile(path));

  /// Desktop builds keep assets as plain files next to the executable, and
  /// the Windows player only opens files.
  static bool get _usesAssetFiles =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;

  static String _assetFile(String assetPath) => p.join(
    p.dirname(Platform.resolvedExecutable),
    'data',
    'flutter_assets',
    assetPath,
  );

  static VideoPlayerController? _controllerForFile(String path) {
    if (defaultTargetPlatform == TargetPlatform.linux) {
      // video_player has no Linux implementation; use the sound server.
      _playOnLinux(path);
      return null;
    }
    return VideoPlayerController.file(
      File(path),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
  }

  static Future<void> _playOnLinux(String path) async {
    for (final command in const ['paplay', 'pw-play', 'aplay']) {
      try {
        final args = command == 'aplay' ? ['-q', path] : [path];
        await Process.start(command, args, mode: ProcessStartMode.detached);
        return;
      } catch (_) {
        // Not installed; try the next one.
      }
    }
  }

  static Future<void> _play(VideoPlayerController? Function() create) async {
    await stop();
    VideoPlayerController? controller;
    try {
      controller = create();
      if (controller == null) return;
      _current = controller;
      await controller.initialize();
      if (!identical(_current, controller)) {
        await controller.dispose();
        return;
      }
      await controller.setVolume(1);
      await controller.play();
      // Free the player once the sound is over (with a cap, in case the
      // player never reports the end).
      final length = controller.value.duration;
      final limit =
          length > Duration.zero && length < const Duration(seconds: 30)
          ? length + const Duration(seconds: 1)
          : const Duration(seconds: 30);
      _cleanup = Timer(limit, () {
        if (identical(_current, controller)) stop();
      });
    } catch (e) {
      Logs().w('Could not play notification sound', e);
      if (identical(_current, controller)) _current = null;
      await controller?.dispose();
    }
  }

  static Future<void> stop() async {
    _cleanup?.cancel();
    _cleanup = null;
    final old = _current;
    _current = null;
    await old?.dispose();
  }
}
