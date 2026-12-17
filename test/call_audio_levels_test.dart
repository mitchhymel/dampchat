import 'package:dampchat/calls/call_audio_levels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

rtc.StatsReport _inbound({
  double? level,
  double? energy,
  double? duration,
  String kind = 'audio',
}) => rtc.StatsReport('in', 'inbound-rtp', 0, {
  'kind': kind,
  'audioLevel': ?level,
  'totalAudioEnergy': ?energy,
  'totalSamplesDuration': ?duration,
});

void main() {
  final t0 = DateTime(2026, 12, 17);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('quiet sound below the server speaking level still counts', () {
    final meter = AudioLevelMeter();
    // About -40 dBFS: soft, well under LiveKit's speaking level.
    expect(meter.measure('a', [_inbound(level: 0.01)], at(0)), isTrue);
  });

  test('silence and comfort noise do not count', () {
    final meter = AudioLevelMeter();
    expect(meter.measure('a', [_inbound(level: 0.0005)], at(0)), isFalse);
    expect(meter.measure('a', [], at(200)), isFalse);
  });

  test('video stats are ignored', () {
    final meter = AudioLevelMeter();
    expect(
      meter.measure('a', [_inbound(level: 0.5, kind: 'video')], at(0)),
      isFalse,
    );
  });

  test('a short sound between polls counts through the energy counters', () {
    final meter = AudioLevelMeter();
    meter.measure('a', [_inbound(level: 0, energy: 0, duration: 1)], at(0));
    // 0.2 s at level 0.05 -> energy 0.05^2 * 0.2; instant level is back to 0.
    expect(
      meter.measure('a', [
        _inbound(level: 0, energy: 0.0005, duration: 1.2),
      ], at(200)),
      isTrue,
    );
  });

  test('stays lit briefly after the sound stops, then goes out', () {
    final meter = AudioLevelMeter();
    meter.measure('a', [_inbound(level: 0.1)], at(0));
    expect(meter.measure('a', [_inbound(level: 0)], at(400)), isTrue);
    expect(meter.measure('a', [_inbound(level: 0)], at(800)), isFalse);
  });
}
