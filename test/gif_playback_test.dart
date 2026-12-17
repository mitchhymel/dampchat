import 'package:dampchat/desktop/background_pause.dart';
import 'package:dampchat/media/gif_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 8×6, three 50 ms frames (same file as gif_player_test.dart).
// dart format off
final _gif = Uint8List.fromList([
  71, 73, 70, 56, 57, 97, 8, 0, 6, 0, 129, 0, 0, 255, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 33, 255, 11, 78, 69, 84, 83,
  67, 65, 80, 69, 50, 46, 48, 3, 1, 1, 0, 0, 33, 249, 4, 0,
  5, 0, 0, 0, 44, 0, 0, 0, 0, 8, 0, 6, 0, 0, 8, 14,
  0, 1, 8, 28, 72, 176, 160, 193, 131, 8, 19, 14, 12, 8, 0, 33,
  249, 4, 1, 5, 0, 1, 0, 44, 0, 0, 0, 0, 8, 0, 6, 0,
  129, 0, 0, 255, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 14, 0,
  1, 8, 28, 72, 176, 160, 193, 131, 8, 19, 14, 12, 8, 0, 33, 249,
  4, 1, 5, 0, 1, 0, 44, 0, 0, 0, 0, 8, 0, 6, 0, 129,
  0, 128, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 14, 0, 1,
  8, 28, 72, 176, 160, 193, 131, 8, 19, 14, 12, 8, 0, 59,
]);
// dart format on

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() {
    GifPlayback.level.value = GifPlayback.defaultLevel;
  });
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  void onWindows(void Function() body) {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  test('levels decide what plays by itself on Windows', () {
    onWindows(() {
      GifPlayback.level.value = GifPlaybackLevel.hoverOnly;
      expect(GifPlayback.emojiPlay, isFalse);
      expect(GifPlayback.inlinePlay, isFalse);
      expect(GifPlayback.hoverToPlay, isTrue);
      GifPlayback.level.value = GifPlaybackLevel.emojiOnly;
      expect(GifPlayback.emojiPlay, isTrue);
      expect(GifPlayback.inlinePlay, isFalse);
      expect(GifPlayback.oneAtATime, isFalse);
      GifPlayback.level.value = GifPlaybackLevel.oneGif;
      expect(GifPlayback.emojiPlay, isTrue);
      expect(GifPlayback.inlinePlay, isFalse);
      expect(GifPlayback.oneAtATime, isTrue);
      GifPlayback.level.value = GifPlaybackLevel.pauseWhileScrolling;
      expect(GifPlayback.inlinePlay, isTrue);
      expect(GifPlayback.oneAtATime, isFalse);
    });
  });

  test('other platforms always play', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      GifPlayback.level.value = GifPlaybackLevel.hoverOnly;
      expect(GifPlayback.emojiPlay, isTrue);
      expect(GifPlayback.inlinePlay, isTrue);
      expect(GifPlayback.hoverToPlay, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('the level is saved', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await GifPlayback.setLevel(GifPlaybackLevel.emojiOnly);
      GifPlayback.level.value = GifPlaybackLevel.always;
      await GifPlayback.load();
      expect(GifPlayback.level.value, GifPlaybackLevel.emojiOnly);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  Future<void> pumpPlayer(WidgetTester tester) => tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(width: 80, height: 60, child: GifPlayer(bytes: _gif)),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await tester.pump();
  });

  testWidgets('a held GIF plays while hovered and on click', (tester) async {
    GifPlayback.level.value = GifPlaybackLevel.hoverOnly;
    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    // Frame timers are real timers, so everything runs in real time.
    Future<void> real(Future<void> Function() f) async {
      await tester.runAsync(() async {
        await f();
        for (var i = 0; i < 6; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await tester.pump();
        }
      });
    }

    await pumpPlayer(tester);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    final still = raw().image;
    await real(() async {});
    expect(raw().image, same(still), reason: 'held still');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await real(() async {
      await mouse.addPointer(location: const Offset(1, 1));
      await mouse.moveTo(tester.getCenter(find.byType(GifPlayer)));
      await tester.pump();
    });
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(raw().image, isNot(same(still)), reason: 'plays on hover');

    await real(() async {
      await mouse.moveTo(const Offset(1, 1));
      await tester.pump();
    });
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    final left = raw().image;
    await real(() async {});
    expect(raw().image, same(left), reason: 'stops when the mouse leaves');

    // A click keeps it playing after the mouse leaves.
    await real(() async {
      await mouse.moveTo(tester.getCenter(find.byType(GifPlayer)));
      await mouse.down(tester.getCenter(find.byType(GifPlayer)));
      await mouse.up();
      await mouse.moveTo(const Offset(1, 1));
      await tester.pump();
    });
    final clicked = raw().image;
    await real(() async {});
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(raw().image, isNot(same(clicked)), reason: 'clicked to play');
    await mouse.removePointer();
  }, variant: windows);

  testWidgets('sliding up starts held GIFs', (tester) async {
    GifPlayback.level.value = GifPlaybackLevel.hoverOnly;
    await pumpPlayer(tester);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    GifPlayback.level.value = GifPlaybackLevel.always;
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
  }, variant: windows);

  testWidgets('one at a time: the lowest GIF plays, hover moves it', (
    tester,
  ) async {
    GifPlayback.level.value = GifPlaybackLevel.oneGif;
    final top = GlobalKey();
    final bottom = GlobalKey();
    RawImage raw(GlobalKey k) => tester.widget<RawImage>(
      find.descendant(of: find.byKey(k), matching: find.byType(RawImage)),
    );
    Future<void> real(Future<void> Function() f) async {
      await tester.runAsync(() async {
        await f();
        for (var i = 0; i < 6; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await tester.pump();
        }
      });
    }

    await real(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(
                width: 80,
                height: 60,
                child: GifPlayer(key: top, bytes: _gif),
              ),
              SizedBox(
                width: 80,
                height: 60,
                child: GifPlayer(key: bottom, bytes: _gif),
              ),
            ],
          ),
        ),
      );
    });
    var topFrame = raw(top).image;
    var bottomFrame = raw(bottom).image;
    await real(() async {});
    expect(raw(top).image, same(topFrame), reason: 'upper one holds still');
    expect(raw(bottom).image, isNot(same(bottomFrame)), reason: 'lowest plays');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await real(() async {
      await mouse.addPointer(location: tester.getCenter(find.byKey(top)));
      await tester.pump();
    });
    topFrame = raw(top).image;
    bottomFrame = raw(bottom).image;
    await real(() async {});
    expect(raw(top).image, isNot(same(topFrame)), reason: 'hovered plays');
    expect(raw(bottom).image, same(bottomFrame), reason: 'only one plays');
    await mouse.removePointer();
  }, variant: windows);
}
