import 'dart:typed_data';

import 'package:dampchat/media/gif_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 8×6, three 50 ms frames, loop count 1 (plays twice then stops in Image).
final _gif = Uint8List.fromList([
  71,
  73,
  70,
  56,
  57,
  97,
  8,
  0,
  6,
  0,
  129,
  0,
  0,
  255,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  33,
  255,
  11,
  78,
  69,
  84,
  83,
  67,
  65,
  80,
  69,
  50,
  46,
  48,
  3,
  1,
  1,
  0,
  0,
  33,
  249,
  4,
  0,
  5,
  0,
  0,
  0,
  44,
  0,
  0,
  0,
  0,
  8,
  0,
  6,
  0,
  0,
  8,
  14,
  0,
  1,
  8,
  28,
  72,
  176,
  160,
  193,
  131,
  8,
  19,
  14,
  12,
  8,
  0,
  33,
  249,
  4,
  1,
  5,
  0,
  1,
  0,
  44,
  0,
  0,
  0,
  0,
  8,
  0,
  6,
  0,
  129,
  0,
  0,
  255,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  8,
  14,
  0,
  1,
  8,
  28,
  72,
  176,
  160,
  193,
  131,
  8,
  19,
  14,
  12,
  8,
  0,
  33,
  249,
  4,
  1,
  5,
  0,
  1,
  0,
  44,
  0,
  0,
  0,
  0,
  8,
  0,
  6,
  0,
  129,
  0,
  128,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  8,
  14,
  0,
  1,
  8,
  28,
  72,
  176,
  160,
  193,
  131,
  8,
  19,
  14,
  12,
  8,
  0,
  59,
]);

void main() {
  testWidgets('loops past the loop count and pauses on tap', (tester) async {
    Size? size;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 80,
              height: 60,
              child: GifPlayer(bytes: _gif, onSize: (s) => size = s),
            ),
          ),
        ),
      );
      // Several loops' worth of frames.
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
      }
    });
    expect(size, const Size(8, 6));
    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    final before = raw().image;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await tester.pump();
    });
    expect(raw().image, isNot(same(before)), reason: 'still animating');

    await tester.tap(find.byType(GifPlayer));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    final paused = raw().image;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();
    });
    expect(raw().image, same(paused), reason: 'paused');
  });
}
