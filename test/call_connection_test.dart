import 'package:dampchat/calls/call_connection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

rtc.StatsReport _r(String id, String type, double ts, Map<String, Object> v) =>
    rtc.StatsReport(id, type, ts, v);

void main() {
  test('reports survive the trip over the data channel', () {
    final sent = ConnectionReport(
      quality: lk.ConnectionQuality.good,
      at: DateTime.now(),
      rttMs: 84.4,
      upLoss: 0.01234,
      downLoss: 0,
      jitterMs: 12,
      upKbps: 950.6,
    );
    final got = ConnectionReport.decode(sent.encode())!;
    expect(got.quality, lk.ConnectionQuality.good);
    expect(got.rttMs, 84);
    expect(got.upLoss, 0.0123);
    expect(got.downLoss, 0);
    expect(got.jitterMs, 12);
    expect(got.upKbps, 951);
    expect(got.downKbps, isNull);
  });

  test('junk and hostile values are ignored', () {
    expect(ConnectionReport.decode([1, 2, 3]), isNull);
    final got = ConnectionReport.decode(
      '{"quality":"nope","rtt_ms":-5,"up_loss":7,"jitter_ms":"x"}'.codeUnits,
    )!;
    expect(got.quality, lk.ConnectionQuality.unknown);
    expect(got.rttMs, isNull);
    expect(got.upLoss, 1);
    expect(got.jitterMs, isNull);
  });

  test('judges quality from the numbers', () {
    expect(ConnectionReport.judge(), lk.ConnectionQuality.unknown);
    expect(
      ConnectionReport.judge(rttMs: 40, loss: 0),
      lk.ConnectionQuality.excellent,
    );
    expect(ConnectionReport.judge(loss: 0.05), lk.ConnectionQuality.good);
    expect(ConnectionReport.judge(rttMs: 900), lk.ConnectionQuality.poor);
  });

  test('measures loss, jitter and bitrate between readings', () {
    final meter = StatsMeter();
    expect(
      meter
          .measureReceived([
            _r('in1', 'inbound-rtp', 1000, {
              'packetsLost': 10,
              'packetsReceived': 1000,
              'bytesReceived': 100000,
              'jitter': 0.01,
            }),
          ])
          .loss,
      isNull,
    );
    final second = meter.measureReceived([
      _r('in1', 'inbound-rtp', 3000, {
        'packetsLost': 20,
        'packetsReceived': 1090,
        'bytesReceived': 350000,
        'jitter': 0.02,
      }),
    ]);
    expect(second.loss, closeTo(0.1, 1e-9));
    expect(second.jitterMs, closeTo(20, 1e-9));
    // 250000 bytes in 2 s.
    expect(second.kbps, closeTo(1000, 1e-9));
  });

  test('own report takes RTT from the active candidate pair', () {
    final meter = StatsMeter();
    final report = meter.measureOwn(
      sent: [
        _r('cp', 'candidate-pair', 1, {
          'nominated': true,
          'currentRoundTripTime': 0.05,
        }),
        _r('ri', 'remote-inbound-rtp', 1, {'fractionLost': 0.02}),
      ],
      received: const [],
      serverQuality: lk.ConnectionQuality.unknown,
    );
    expect(report.rttMs, closeTo(50, 1e-9));
    expect(report.upLoss, 0.02);
    expect(report.quality, lk.ConnectionQuality.excellent);
  });
}
