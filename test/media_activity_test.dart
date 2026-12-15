import 'dart:typed_data';

import 'package:dampchat/diagnostics/media_activity.dart';
import 'package:dampchat/diagnostics/redact.dart';
import 'package:dampchat/media/gif_player.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 2-frame 1x1 animated GIF.
final _animatedGif = Uint8List.fromList([
  0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x80, 0x00, //
  0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0x21, 0xff, 0x0b, 0x4e, 0x45,
  0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2e, 0x30, 0x03, 0x01, 0x00,
  0x00, 0x00, 0x21, 0xf9, 0x04, 0x00, 0x0a, 0x00, 0x00, 0x00, 0x2c, 0x00,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x44, 0x01,
  0x00, 0x21, 0xf9, 0x04, 0x00, 0x0a, 0x00, 0x00, 0x00, 0x2c, 0x00, 0x00,
  0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x4c, 0x01, 0x00,
  0x3b,
]);

void main() {
  late List<String> lines;
  setUp(() {
    MediaActivity.instance.reset();
    lines = [];
    MediaActivity.instance
      ..logOverride = lines.add
      ..logging = true;
  });
  tearDown(() => MediaActivity.instance.reset());

  test('summarises counts, singular and plural', () {
    final a = MediaActivityToken(ActiveMediaKind.gif)..active = true;
    final b = MediaActivityToken(ActiveMediaKind.gif)..active = true;
    final c = MediaActivityToken(ActiveMediaKind.webEmbed)..active = true;
    expect(MediaActivity.instance.summary, '2 GIFs playing, 1 web embed');
    a.dispose();
    b.dispose();
    c.dispose();
    expect(MediaActivity.instance.summary, 'nothing animated');
  });

  test('a token counts once however often it is switched on', () {
    final t = MediaActivityToken(ActiveMediaKind.videoPlaying);
    t.active = true;
    t.active = true;
    expect(MediaActivity.instance.count(ActiveMediaKind.videoPlaying), 1);
    t.dispose();
    t.dispose();
    expect(MediaActivity.instance.count(ActiveMediaKind.videoPlaying), 0);
  });

  test('logs once per settled change, and not repeats', () {
    MediaActivity.instance.flush();
    expect(lines, isEmpty);
    final t = MediaActivityToken(ActiveMediaKind.youtube)..active = true;
    MediaActivity.instance.flush();
    expect(lines, ['Media on screen: 1 YouTube player']);
    // On and off again before settling: same line, not logged twice.
    t.active = false;
    t.active = true;
    MediaActivity.instance.flush();
    expect(lines, hasLength(1));
    t.dispose();
    MediaActivity.instance.flush();
    expect(lines.last, 'Media on screen: nothing animated');
  });

  test('nothing is logged before anything played', () {
    MediaActivityToken(ActiveMediaKind.emote)
      ..active = true
      ..active = false;
    MediaActivity.instance.flush();
    expect(lines, isEmpty);
  });

  test('lines survive redaction unchanged', () {
    for (final kind in ActiveMediaKind.values) {
      MediaActivityToken(kind).active = true;
      MediaActivityToken(kind).active = true;
    }
    final line = 'Media on screen: ${MediaActivity.instance.summary}';
    expect(redact(line), line);
  });

  testWidgets('leaves no timer behind when not logging', (tester) async {
    MediaActivity.instance.logging = false;
    MediaActivityToken(ActiveMediaKind.gif).active = true;
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a playing GifPlayer counts, and stops counting when gone', (
    tester,
  ) async {
    MediaActivity.instance.logging = false;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 10,
            height: 10,
            child: GifPlayer(bytes: _animatedGif),
          ),
        ),
      );
      for (
        var i = 0;
        i < 50 && MediaActivity.instance.count(ActiveMediaKind.gif) == 0;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(MediaActivity.instance.count(ActiveMediaKind.gif), 1);
    await tester.pumpWidget(const SizedBox());
    expect(MediaActivity.instance.count(ActiveMediaKind.gif), 0);
  });
}
