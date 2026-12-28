import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:dampchat/media/image_viewer_page.dart';
import 'package:dampchat/media/media_pager_page.dart';
import 'package:dampchat/media/room_media_page.dart';
import 'package:dampchat/media/video_player_page.dart';
import 'package:dampchat/widgets/swipe_to_dismiss.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Message [i] of the room: every third one is a picture.
Map<String, Object?> _message(int i) => {
  'event_id': '\$e$i',
  'type': 'm.room.message',
  'sender': '@sam:localhost',
  'origin_server_ts': 1700000000000 + i * 60000,
  'content': i == _video
      ? {
          'msgtype': 'm.video',
          'body': 'clip$i.mp4',
          'url': 'mxc://localhost/clip$i',
          'info': {'mimetype': 'video/mp4', 'w': 100, 'h': 100},
        }
      : i % 3 == 0
      ? {
          'msgtype': 'm.image',
          'body': 'pic$i.png',
          'url': 'mxc://localhost/pic$i',
          'info': {'mimetype': 'image/png', 'w': 100, 'h': 100},
        }
      : {'msgtype': 'm.text', 'body': 'text $i'},
};

const _count = 60;

/// This one's a video instead. (No player in tests, so it shows an error,
/// which is enough to swipe on.)
const _video = 1;

final phones = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});

void main() {
  late Room room;
  final requests = <Uri>[];
  var failContext = false;

  /// When set, the server holds back newer messages until it completes.
  Completer<void>? hold;

  /// A server whose room holds messages 0 (oldest) to 59; tokens are the
  /// number of messages before that point.
  Future<http.Response> serve(http.Request r) async {
    requests.add(r.url);
    http.Response json(Object body) => http.Response(jsonEncode(body), 200);
    final path = r.url.path;
    if (path.contains('/context/')) {
      if (failContext) {
        return http.Response('{"errcode":"M_UNKNOWN"}', 500);
      }
      final i = int.parse(
        Uri.decodeComponent(path.split('/').last).substring(2),
      );
      final from = (i - 2).clamp(0, _count);
      final to = (i + 3).clamp(0, _count);
      return json({
        'start': '$from',
        'end': '$to',
        'event': _message(i),
        'events_before': [for (var n = i - 1; n >= from; n--) _message(n)],
        'events_after': [for (var n = i + 1; n < to; n++) _message(n)],
      });
    }
    if (path.endsWith('/messages')) {
      final q = r.url.queryParameters;
      const page = 4;
      if (q['dir'] == 'f') {
        await hold?.future;
        final from = int.parse(q['from']!);
        final to = (from + page).clamp(0, _count);
        return json({
          'start': '$from',
          'end': ?(from == to ? null : '$to'),
          'chunk': [for (var n = from; n < to; n++) _message(n)],
        });
      }
      final from = int.parse(q['from'] ?? '$_count');
      final to = (from - page).clamp(0, _count);
      return json({
        'start': '$from',
        'end': ?(to == 0 ? null : '$to'),
        'chunk': [for (var n = from - 1; n >= to; n--) _message(n)],
      });
    }
    if (path.contains('/download/')) {
      return http.Response.bytes(_png, 200);
    }
    if (path.endsWith('/versions'))
      return json({
        'versions': ['v1.11'],
      });
    if (path.contains('/state/m.room.member/')) {
      return json({'membership': 'join', 'displayname': 'Sam'});
    }
    return json({});
  }

  Event event(int i) => Event.fromJson(_message(i), room);

  setUp(() async {
    sqfliteFfiInit();
    requests.clear();
    failContext = false;
    hold = null;
    final client = Client(
      'test',
      httpClient: MockClient(serve),
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(
          ':memory:',
          options: OpenDatabaseOptions(singleInstance: false),
        ),
      ),
    );
    client.homeserver = Uri.parse('https://localhost');
    client.accessToken = 'token';
    room = Room(id: '!r:localhost', client: client);
  });

  List<String> names(RoomMediaLoader l) => [
    for (final e in l.items(RoomMediaKind.visual)) e.body,
  ];

  group('RoomMediaLoader.around', () {
    test('finds pictures on both sides, newest first', () async {
      final loader = RoomMediaLoader.around(event(30));
      expect(names(loader), ['pic30.png']);
      await Future.wait([
        loader.ensure(RoomMediaKind.visual, 4),
        loader.ensureNewer(RoomMediaKind.visual, 3),
      ]);
      final got = names(loader);
      final at = got.indexOf('pic30.png');
      expect(got.sublist(at - 3, at + 2), [
        'pic39.png', 'pic36.png', 'pic33.png', 'pic30.png', 'pic27.png', //
      ]);
      expect(got.toSet().length, got.length);
      // One lookup of the message's place, shared by both directions.
      expect(requests.where((u) => u.path.contains('/context/')), hasLength(1));
      loader.dispose();
    });

    test('stops at both ends of the room', () async {
      final loader = RoomMediaLoader.around(event(30));
      await loader.ensure(RoomMediaKind.visual, 1000);
      await loader.ensureNewer(RoomMediaKind.visual, 1000);
      expect(loader.done, isTrue);
      expect(loader.newerDone, isTrue);
      expect(names(loader), [
        for (var i = 57; i > 0; i -= 3) 'pic$i.png',
        'clip1.mp4',
        'pic0.png',
      ]);
      loader.dispose();
    });

    test('tries again after a failure', () async {
      failContext = true;
      final loader = RoomMediaLoader.around(event(30));
      await loader.ensureNewer(RoomMediaKind.visual, 1);
      expect(loader.newerError, isNotNull);
      expect(names(loader), ['pic30.png']);
      failContext = false;
      await loader.ensureNewer(RoomMediaKind.visual, 1);
      expect(loader.newerError, isNull);
      expect(names(loader).first, isNot('pic30.png'));
      loader.dispose();
    });
  });

  group('viewer opened from the chat', () {
    /// Lets requests, which run in real time, and frames take turns.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> open(WidgetTester tester, int i) async {
      const tag = 'hero';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.bottomLeft,
                child: GestureDetector(
                  onTap: () => MediaPagerPage.openFromChat(
                    context,
                    event(i),
                    heroTag: tag,
                    placeholder: _png,
                  ),
                  child: Hero(
                    tag: tag,
                    child: Image.memory(
                      _png,
                      key: const ValueKey('thumb'),
                      width: 80,
                      height: 80,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('thumb')));
      await settle(tester);
    }

    String shown(WidgetTester tester) =>
        tester.widget<ImageViewerPage>(find.byType(ImageViewerPage)).event.body;

    Future<void> swipe(WidgetTester tester, double dx) async {
      await tester.fling(find.byType(PageView), Offset(dx, 0), 1500);
      await settle(tester);
    }

    testWidgets('older pictures are to the left, newer to the right', (
      tester,
    ) async {
      await open(tester, 30);
      // The picture stays put while others load in around it.
      expect(shown(tester), 'pic30.png');
      await swipe(tester, 400);
      expect(shown(tester), 'pic27.png');
      await swipe(tester, -400);
      expect(shown(tester), 'pic30.png');
      for (var i = 33; i <= 57; i += 3) {
        await swipe(tester, -400);
        expect(shown(tester), 'pic$i.png');
      }
      // The newest: nothing further.
      await swipe(tester, -400);
      expect(shown(tester), 'pic57.png');
    });

    testWidgets('newer pictures arriving mid-swipe wait for its end', (
      tester,
    ) async {
      hold = Completer();
      await open(tester, 30);
      expect(shown(tester), 'pic30.png');
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      final g = await tester.startGesture(const Offset(400, 300));
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(200, 0));
      hold!.complete();
      await settle(tester);
      // Still under the finger, a quarter of the way to the next.
      expect(pages.page, closeTo(0.25, 0.05));
      await g.up();
      await settle(tester);
      expect(shown(tester), 'pic30.png');
      expect(pages.page, greaterThanOrEqualTo(1));
      await swipe(tester, -400);
      expect(shown(tester), 'pic33.png');
      await swipe(tester, 400);
      await swipe(tester, 400);
      expect(shown(tester), 'pic27.png');
    });

    for (final dir in [1.0, -1.0]) {
      testWidgets('dragging ${dir > 0 ? 'down' : 'up'} closes it', (
        tester,
      ) async {
        await open(tester, 30);
        final thumb = find.byKey(const ValueKey('thumb'));
        final g = await tester.startGesture(const Offset(400, 300));
        await g.moveBy(Offset(0, 30 * dir));
        await g.moveBy(Offset(0, 130 * dir));
        await tester.pump();
        // The chat shows through while dragging.
        expect(find.byType(Scaffold), findsNWidgets(3));
        await g.up();
        await settle(tester);
        expect(find.byType(MediaPagerPage), findsNothing);
        expect(thumb, findsOneWidget);
      }, variant: phones);
    }

    testWidgets('a slow drag closes it on a real Android phone', (
      tester,
    ) async {
      // Android tells the app its own, shorter, touch slop. The image
      // viewer's pan listens to it, so the drag to close has to as well.
      tester.view.gestureSettings = ui.GestureSettings(
        physicalTouchSlop: 8 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.reset);
      await open(tester, 30);
      final g = await tester.startGesture(const Offset(400, 300));
      for (var i = 0; i < 80; i++) {
        await g.moveBy(const Offset(0, 2));
      }
      await g.up();
      await settle(tester);
      expect(find.byType(MediaPagerPage), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('closes after swiping to another picture too', (tester) async {
      await open(tester, 30);
      await swipe(tester, 400);
      await tester.fling(find.byType(PageView), const Offset(0, 90), 1500);
      await settle(tester);
      expect(find.byType(MediaPagerPage), findsNothing);
      // The picture in the chat is back, though nothing flew to it.
      expect(find.byKey(const ValueKey('thumb')), findsOneWidget);
    }, variant: phones);

    testWidgets('a video opened from the chat swipes and closes too', (
      tester,
    ) async {
      await open(tester, _video);
      expect(find.byType(VideoPlayerPage), findsOneWidget);
      await swipe(tester, -400);
      expect(shown(tester), 'pic3.png');
      await swipe(tester, 400);
      expect(find.byType(VideoPlayerPage), findsOneWidget);
      for (final dy in [40.0, 300.0]) {
        expect(find.byType(MediaPagerPage), findsOneWidget);
        await tester.timedDrag(
          find.byType(PageView),
          Offset(0, dy),
          const Duration(milliseconds: 800),
        );
        await settle(tester);
      }
      expect(find.byType(MediaPagerPage), findsNothing);
    }, variant: phones);

    testWidgets('arrow keys and buttons follow the same order', (tester) async {
      await open(tester, 30);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(shown(tester), 'pic27.png');
      await tester.tap(find.byTooltip('Newer'));
      await settle(tester);
      expect(shown(tester), 'pic30.png');
      expect(
        tester.getCenter(find.byTooltip('Newer')).dx,
        greaterThan(tester.getCenter(find.byTooltip('Older')).dx),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a short drag springs back', (tester) async {
      await open(tester, 30);
      final before = tester.getRect(find.byType(PageView));
      for (var n = 0; n < 2; n++) {
        await tester.timedDrag(
          find.byType(PageView),
          const Offset(0, 60),
          const Duration(seconds: 1),
        );
        await settle(tester);
        expect(find.byType(MediaPagerPage), findsOneWidget);
        expect(tester.getRect(find.byType(PageView)), before);
        // Opaque again: the chat below isn't painted.
        expect(find.byKey(const ValueKey('thumb')), findsNothing);
      }
      await swipe(tester, 400);
      expect(shown(tester), 'pic27.png');
    }, variant: phones);

    testWidgets('a zoomed picture pans instead', (tester) async {
      await open(tester, 30);
      await tester.tap(find.byTooltip('Zoom in'));
      await settle(tester);
      await tester.fling(find.byType(PageView), const Offset(0, 200), 1500);
      await settle(tester);
      expect(find.byType(MediaPagerPage), findsOneWidget);
    }, variant: phones);

    testWidgets('a vertical pinch zooms instead', (tester) async {
      await open(tester, 30);
      final a = await tester.startGesture(const Offset(400, 280), pointer: 71);
      final b = await tester.startGesture(const Offset(400, 320), pointer: 72);
      for (var n = 0; n < 10; n++) {
        await a.moveBy(const Offset(0, -20));
        await b.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await settle(tester);
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      expect(
        viewer.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(1.5),
      );
      expect(find.byType(MediaPagerPage), findsOneWidget);
    }, variant: phones);

    testWidgets('dragging down does nothing elsewhere', (tester) async {
      await open(tester, 30);
      await tester.fling(find.byType(PageView), const Offset(0, 300), 1500);
      await settle(tester);
      expect(find.byType(MediaPagerPage), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  test('swipe to dismiss is for phones and tablets', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(SwipeToDismiss.supported, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(SwipeToDismiss.supported, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(SwipeToDismiss.supported, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
