import 'dart:convert';
import 'dart:math';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

/// LiveKit data topic dampchat clients use to share how their own
/// connection is doing, so everyone can see everyone's (the call server
/// only tells each client about itself and the people it receives media
/// from, and only when it changes).
const connectionReportTopic = 'com.dampchat.call.connection';

/// How a connection is doing: the call server's verdict plus the numbers
/// behind it, measured from WebRTC stats.
class ConnectionReport {
  final lk.ConnectionQuality quality;

  /// Round trip time to the call server, in milliseconds.
  final double? rttMs;

  /// Share of packets lost on the way to the call server (0 to 1).
  final double? upLoss;

  /// Share of packets lost on the way from the call server (0 to 1).
  final double? downLoss;

  /// Jitter of incoming media, in milliseconds.
  final double? jitterMs;

  final double? upKbps;
  final double? downKbps;

  /// When this was measured or received.
  final DateTime at;

  const ConnectionReport({
    required this.quality,
    required this.at,
    this.rttMs,
    this.upLoss,
    this.downLoss,
    this.jitterMs,
    this.upKbps,
    this.downKbps,
  });

  /// Reports older than this are ignored (they left, or stopped sending).
  static const staleAfter = Duration(seconds: 15);

  bool get isStale => DateTime.now().difference(at) > staleAfter;

  Map<String, Object?> toJson() => {
    'v': 1,
    'quality': quality.name,
    'rtt_ms': ?_round(rttMs),
    'up_loss': ?_round(upLoss, 4),
    'down_loss': ?_round(downLoss, 4),
    'jitter_ms': ?_round(jitterMs),
    'up_kbps': ?_round(upKbps),
    'down_kbps': ?_round(downKbps),
  };

  List<int> encode() => utf8.encode(jsonEncode(toJson()));

  static ConnectionReport? decode(List<int> data) {
    try {
      final json = jsonDecode(utf8.decode(data));
      if (json is! Map) return null;
      double? n(String k) {
        final v = json[k];
        return v is num && v.isFinite && v >= 0 ? v.toDouble() : null;
      }

      final q = lk.ConnectionQuality.values
          .where((q) => q.name == json['quality'])
          .firstOrNull;
      return ConnectionReport(
        quality: q ?? lk.ConnectionQuality.unknown,
        at: DateTime.now(),
        rttMs: n('rtt_ms'),
        upLoss: n('up_loss')?.clamp(0, 1),
        downLoss: n('down_loss')?.clamp(0, 1),
        jitterMs: n('jitter_ms'),
        upKbps: n('up_kbps'),
        downKbps: n('down_kbps'),
      );
    } catch (_) {
      return null;
    }
  }

  static double? _round(double? v, [int digits = 0]) {
    if (v == null || !v.isFinite) return null;
    final f = pow(10, digits);
    return (v * f).round() / f;
  }

  /// A rough verdict from the numbers, for when the call server hasn't
  /// given one.
  static lk.ConnectionQuality judge({
    double? rttMs,
    double? loss,
    double? jitterMs,
  }) {
    if (rttMs == null && loss == null && jitterMs == null) {
      return lk.ConnectionQuality.unknown;
    }
    final l = loss ?? 0;
    final r = rttMs ?? 0;
    final j = jitterMs ?? 0;
    if (l > 0.1 || r > 600 || j > 100) return lk.ConnectionQuality.poor;
    if (l > 0.03 || r > 300 || j > 40) return lk.ConnectionQuality.good;
    return lk.ConnectionQuality.excellent;
  }
}

/// How one person's media reaches this device: loss and jitter of their
/// tracks as received here. Works for anyone, Element Call users included.
class ReceiveStats {
  final double? loss;
  final double? jitterMs;
  final double? kbps;
  const ReceiveStats({this.loss, this.jitterMs, this.kbps});
}

/// Turns WebRTC stats into [ConnectionReport] numbers. Counters are
/// cumulative, so it keeps the last reading of each stream to work out
/// rates since the previous measurement.
class StatsMeter {
  final _last = <String, _Counters>{};

  /// Our own connection, from the stats of everything we send and
  /// receive.
  ConnectionReport measureOwn({
    required List<rtc.StatsReport> sent,
    required List<rtc.StatsReport> received,
    required lk.ConnectionQuality serverQuality,
  }) {
    final all = {
      for (final r in [...sent, ...received]) r.id: r,
    }.values;
    double? rtt;
    for (final r in all) {
      if (r.type != 'candidate-pair') continue;
      final v = r.values;
      final active = v['nominated'] == true || v['state'] == 'succeeded';
      final t = v['currentRoundTripTime'];
      if (active && t is num && t > 0) {
        rtt = rtt == null ? t * 1000.0 : min(rtt, t * 1000.0);
      }
    }
    // Loss on the way up, as the server reports it back.
    final upLosses = <double>[];
    for (final r in all) {
      if (r.type != 'remote-inbound-rtp') continue;
      final f = r.values['fractionLost'];
      if (f is num) upLosses.add(f.toDouble());
      final t = r.values['roundTripTime'];
      if (rtt == null && t is num && t > 0) rtt = t * 1000.0;
    }
    final up = _rate(sent, 'outbound-rtp', 'bytesSent');
    final down = _inbound(received);
    final quality = serverQuality != lk.ConnectionQuality.unknown
        ? serverQuality
        : ConnectionReport.judge(
            rttMs: rtt,
            loss: [
              ...upLosses,
              ?down.loss,
            ].fold<double?>(null, (a, b) => a == null ? b : max(a, b)),
            jitterMs: down.jitterMs,
          );
    return ConnectionReport(
      quality: quality,
      at: DateTime.now(),
      rttMs: rtt,
      upLoss: upLosses.isEmpty
          ? null
          : upLosses.reduce((a, b) => a + b) / upLosses.length,
      downLoss: down.loss,
      jitterMs: down.jitterMs,
      upKbps: up,
      downKbps: down.kbps,
    );
  }

  /// How someone's tracks reach us.
  ReceiveStats measureReceived(List<rtc.StatsReport> received) =>
      _inbound(received);

  ReceiveStats _inbound(List<rtc.StatsReport> reports) {
    var lost = 0.0;
    var got = 0.0;
    var counted = false;
    double? jitter;
    for (final r in reports) {
      if (r.type != 'inbound-rtp') continue;
      final v = r.values;
      final j = v['jitter'];
      if (j is num) jitter = max(jitter ?? 0, j * 1000.0);
      final now = _Counters.from(r);
      final before = _last[r.id];
      if (before != null && now.packetsReceived >= before.packetsReceived) {
        lost += max(0, now.packetsLost - before.packetsLost);
        got += now.packetsReceived - before.packetsReceived;
        counted = true;
      }
    }
    final kbps = _rate(reports, 'inbound-rtp', 'bytesReceived');
    for (final r in reports) {
      if (r.type == 'inbound-rtp') _last[r.id] = _Counters.from(r);
    }
    return ReceiveStats(
      loss: counted && lost + got > 0 ? lost / (lost + got) : null,
      jitterMs: jitter,
      kbps: kbps,
    );
  }

  /// Kilobits per second of [field] summed over reports of [type].
  double? _rate(List<rtc.StatsReport> reports, String type, String field) {
    double? total;
    for (final r in reports) {
      if (r.type != type) continue;
      final bytes = r.values[field];
      if (bytes is! num) continue;
      final key = '${r.id}/$field';
      final before = _last[key];
      _last[key] = _Counters(bytes: bytes.toDouble(), ts: r.timestamp);
      if (before == null || r.timestamp <= before.ts) continue;
      final seconds = (r.timestamp - before.ts) / 1000;
      final kbps = (bytes - before.bytes) * 8 / 1000 / seconds;
      if (kbps >= 0) total = (total ?? 0) + kbps;
    }
    return total;
  }
}

class _Counters {
  final double packetsLost;
  final double packetsReceived;
  final double bytes;
  final double ts;

  _Counters({
    this.packetsLost = 0,
    this.packetsReceived = 0,
    this.bytes = 0,
    this.ts = 0,
  });

  factory _Counters.from(rtc.StatsReport r) {
    double n(String k) {
      final v = r.values[k];
      return v is num ? v.toDouble() : 0;
    }

    return _Counters(
      packetsLost: n('packetsLost'),
      packetsReceived: n('packetsReceived'),
      ts: r.timestamp.toDouble(),
    );
  }
}
