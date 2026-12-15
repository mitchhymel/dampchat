import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_log.dart';

/// Kinds of GPU-heavy things on screen that [MediaActivity] counts.
enum ActiveMediaKind {
  gif('GIF playing', 'GIFs playing'),
  emote('animated emoji playing', 'animated emoji playing'),
  pickerGif('GIF picker cell', 'GIF picker cells'),
  pickerGifPlaying('picker GIF playing', 'picker GIFs playing'),
  videoPreview('video first-frame preview', 'video first-frame previews'),
  videoOpen('video open', 'videos open'),
  videoPlaying('video playing', 'videos playing'),
  youtube('YouTube player', 'YouTube players'),
  webEmbed('web embed', 'web embeds'),
  call('call', 'calls');

  final String one;
  final String many;
  const ActiveMediaKind(this.one, this.many);
}

/// Notes in the diagnostic log what animated or GPU-heavy media is on
/// screen, so a crash in the graphics driver (which takes the whole app
/// down with no Dart stack) can be matched to what was showing.
///
/// Widgets hold a [MediaActivityToken] and switch it on while their media
/// is live. After the counts have been steady for [settle], one line like
/// "Media on screen: 3 GIFs playing, 1 web embed" is logged, and only when
/// it differs from the last one. Only counts are logged: no content, no
/// URLs, no rooms.
class MediaActivity {
  MediaActivity._();
  static final instance = MediaActivity._();

  /// Quiet time before a change is logged, so scrolling past a run of
  /// GIFs logs once rather than for every cell.
  static Duration settle = const Duration(seconds: 2);

  /// Whether changes are logged. [AppLog.start] turns it on for the app;
  /// off (widget tests) it only counts, so it leaves no timers behind.
  bool logging = false;

  final _counts = <ActiveMediaKind, int>{};
  Timer? _timer;
  String? _lastLogged;

  /// Replaces [AppLog] in tests.
  @visibleForTesting
  void Function(String line)? logOverride;

  /// Current count of [kind].
  int count(ActiveMediaKind kind) => _counts[kind] ?? 0;

  /// The counts as one line, e.g. "2 GIFs playing, 1 video open", or
  /// "nothing animated" when everything is zero.
  String get summary {
    final parts = [
      for (final kind in ActiveMediaKind.values)
        if (count(kind) > 0)
          '${count(kind)} ${count(kind) == 1 ? kind.one : kind.many}',
    ];
    return parts.isEmpty ? 'nothing animated' : parts.join(', ');
  }

  void _change(ActiveMediaKind kind, int delta) {
    final n = count(kind) + delta;
    if (n <= 0) {
      _counts.remove(kind);
    } else {
      _counts[kind] = n;
    }
    if (!logging) return;
    _timer?.cancel();
    _timer = Timer(settle, _log);
  }

  void _log() {
    _timer = null;
    final line = summary;
    // Nothing worth a line before anything has ever played.
    if (line == _lastLogged || (_lastLogged == null && _counts.isEmpty)) {
      return;
    }
    _lastLogged = line;
    final message = 'Media on screen: $line';
    final log = logOverride;
    if (log != null) {
      log(message);
    } else {
      AppLog.instance.info(message);
    }
  }

  /// Logs a pending change now (tests).
  @visibleForTesting
  void flush() {
    if (_timer == null) return;
    _timer!.cancel();
    _log();
  }

  @visibleForTesting
  void reset() {
    _timer?.cancel();
    _timer = null;
    _counts.clear();
    _lastLogged = null;
    logOverride = null;
    logging = false;
  }
}

/// One widget's share of [MediaActivity]: counts once while [active].
class MediaActivityToken {
  final ActiveMediaKind kind;
  bool _active = false;

  MediaActivityToken(this.kind);

  bool get active => _active;

  set active(bool value) {
    if (value == _active) return;
    _active = value;
    MediaActivity.instance._change(kind, value ? 1 : -1);
  }

  /// Stops counting; call from the widget's dispose.
  void dispose() => active = false;
}
