import 'dart:math';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

/// Tells whether any sound is coming from a person in a call, measured on
/// this device from WebRTC stats.
///
/// The call server (LiveKit) marks people as speaking only once their
/// voice stays above a fairly high level for a while, so quiet talking,
/// laughs and short noises don't light up their tile. This measures the
/// audio itself instead: the microphone we send (our own tile) and each
/// person's audio as it arrives here, so a tile lights up whenever there's
/// something to hear.
class AudioLevelMeter {
  /// Below this (linear, 0 to 1; about -50 dBFS) is silence: a muted
  /// room, or the comfort noise a quiet sender's codec fills gaps with.
  static const threshold = 0.003;

  /// How long a tile stays lit after the last sound, so it doesn't flicker
  /// between words.
  static const hold = Duration(milliseconds: 600);

  final _last = <String, ({double energy, double duration})>{};
  final _heardAt = <String, DateTime>{};

  /// Takes a fresh round of stats for one person ([key]) and returns
  /// whether they're audible now (or were, within [hold]).
  bool measure(String key, List<rtc.StatsReport> reports, DateTime now) {
    final level = _level(key, reports);
    if (level != null && level >= threshold) _heardAt[key] = now;
    final at = _heardAt[key];
    return at != null && now.difference(at) < hold;
  }

  /// Forgets people no longer in the call.
  void retain(Set<String> keys) {
    _heardAt.removeWhere((k, _) => !keys.contains(k));
    _last.removeWhere((k, _) => !keys.contains(k.split('|').first));
  }

  /// The loudest audio level in [reports] since the last round.
  ///
  /// Averages over the whole gap from the energy counters when the stats
  /// have them (so a short sound between two polls still counts), else
  /// takes the instant `audioLevel`.
  double? _level(String key, List<rtc.StatsReport> reports) {
    double? loudest;
    for (final r in reports) {
      final v = r.values;
      if (r.type != 'media-source' && r.type != 'inbound-rtp') continue;
      final kind = v['kind'] ?? v['mediaType'];
      if (kind != null && kind != 'audio') continue;
      double? level;
      final energy = v['totalAudioEnergy'];
      final duration = v['totalSamplesDuration'];
      if (energy is num && duration is num) {
        final id = '$key|${r.id}';
        final before = _last[id];
        _last[id] = (energy: energy.toDouble(), duration: duration.toDouble());
        if (before != null) {
          final dt = duration - before.duration;
          final de = energy - before.energy;
          if (dt > 0 && de >= 0) level = sqrt(de / dt);
        }
      }
      // Instant level as well: some platforms keep the energy counters at
      // zero.
      final instant = v['audioLevel'];
      if (instant is num) level = max(level ?? 0, instant.toDouble());
      if (level != null) loudest = max(loudest ?? 0, level);
    }
    return loudest;
  }
}
