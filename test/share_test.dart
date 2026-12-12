import 'dart:io';
import 'dart:typed_data';

import 'package:dampchat/media/attachment_sender.dart';
import 'package:dampchat/share/share_history.dart';
import 'package:dampchat/share/share_receiver.dart';
import 'package:dampchat/share/share_target_page.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('ShareReceiver.parse', () {
    test('keeps files that exist and the text', () async {
      final dir = await Directory.systemTemp.createTemp('share_test');
      final file = File('${dir.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
      final content = ShareReceiver.parse({
        'files': [file.path, '${dir.path}/gone.png'],
        'text': '  https://example.com  ',
      });
      expect(content.files.map((f) => f.name), ['photo.jpg']);
      expect(await content.files.single.read(), [1, 2, 3]);
      expect(content.text, 'https://example.com');
      await dir.delete(recursive: true);
    });

    test('anything else is an empty share', () {
      expect(ShareReceiver.parse(null).isEmpty, isTrue);
      expect(ShareReceiver.parse({'files': 'x', 'text': 3}).isEmpty, isTrue);
    });
  });

  test('two shares merge into one', () {
    final a = SharedContent(
      files: [AttachmentSource.bytes('a.png', Uint8List(1))],
      text: 'first',
    );
    final b = SharedContent(
      files: [AttachmentSource.bytes('b.png', Uint8List(1))],
    );
    final merged = a.merge(b).merge(const SharedContent(text: 'second'));
    expect(merged.files.map((f) => f.name), ['a.png', 'b.png']);
    expect(merged.text, 'first\nsecond');
  });

  test('ShareDelivery hands a share to its room once', () {
    var changes = 0;
    void count() => changes++;
    ShareDelivery.changes.addListener(count);
    ShareDelivery.deliver('!a:x', const SharedContent(text: 'one'));
    ShareDelivery.deliver('!a:x', const SharedContent(text: 'two'));
    ShareDelivery.changes.removeListener(count);
    expect(changes, 2);
    expect(ShareDelivery.takeFor('!b:x'), isNull);
    expect(ShareDelivery.takeFor('!a:x')?.text, 'one\ntwo');
    expect(ShareDelivery.takeFor('!a:x'), isNull);
  });

  test('history ranks often and lately shared chats first', () {
    final now = DateTime(2026, 12, 12);
    final lately = ShareHistory.score((count: 2, last: now), now);
    final oftenButOld = ShareHistory.score(
      (count: 6, last: now.subtract(const Duration(days: 30))),
      now,
    );
    final often = ShareHistory.score((count: 6, last: now), now);
    expect(often, greaterThan(lately));
    expect(lately, greaterThan(oftenButOld));
  });

  group('Share to… picker', () {
    late Client client;
    late Room alpha, beta, dm, space;

    setUpAll(() async {
      sqfliteFfiInit();
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      client = Client(
        'test',
        database: await MatrixSdkDatabase.init(
          'test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
        ),
      );
      Room room(String id, String name, {Membership m = Membership.join}) {
        final r = Room(id: id, client: client, membership: m);
        // ignore: invalid_use_of_internal_member
        r.setState(
          Event(
            type: EventTypes.RoomName,
            stateKey: '',
            content: {'name': name},
            eventId: '\$$id-name',
            senderId: '@me:x',
            originServerTs: DateTime(2026, 12, 10),
            room: r,
          ),
        );
        client.rooms.add(r);
        return r;
      }

      space = room('!space:x', 'Gaming');
      // ignore: invalid_use_of_internal_member
      space.setState(
        Event(
          type: EventTypes.RoomCreate,
          stateKey: '',
          content: {'type': 'm.space'},
          eventId: '\$space-create',
          senderId: '@me:x',
          originServerTs: DateTime(2026, 12, 10),
          room: space,
        ),
      );
      alpha = room('!alpha:x', 'Alpha');
      beta = room('!beta:x', 'Beta');
      // ignore: invalid_use_of_internal_member
      space.setState(
        Event(
          type: EventTypes.SpaceChild,
          stateKey: beta.id,
          content: {
            'via': ['x'],
          },
          eventId: '\$space-child',
          senderId: '@me:x',
          originServerTs: DateTime(2026, 12, 10),
          room: space,
        ),
      );
      dm = room('!dm:x', 'Bob');
      client.accountData['m.direct'] = BasicEvent(
        type: 'm.direct',
        content: {
          '@bob:x': [dm.id],
        },
      );
      room('!left:x', 'Left behind', m: Membership.leave);
    });

    Future<(Room, SharedContent)?> open(
      WidgetTester tester,
      SharedContent content,
    ) async {
      (Room, SharedContent)? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDampTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showShareTarget(context, client, content),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('lists chats, not spaces or rooms left', (tester) async {
      await open(tester, const SharedContent(text: 'https://example.com'));
      expect(find.text('Share to…'), findsOneWidget);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Bob'), findsOneWidget);
      expect(find.text('Left behind'), findsNothing);
      // Gaming is a filter pill (and Beta's space), not a chat to send to.
      expect(find.widgetWithText(ChoiceChip, 'Gaming'), findsOneWidget);
      expect(find.text('Gaming'), findsNWidgets(2));
      // The shared link is the message, ready to edit.
      expect(
        find.widgetWithText(TextField, 'https://example.com'),
        findsOneWidget,
      );
    });

    testWidgets('search and filters narrow the list', (tester) async {
      await open(tester, const SharedContent(text: 'hi'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Search chats and people'),
        'alp',
      );
      await tester.pump();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsNothing);

      await tester.enterText(find.widgetWithText(TextField, 'alp'), '');
      await tester.tap(find.text('People'));
      await tester.pump();
      expect(find.text('Bob'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Gaming'));
      await tester.pump();
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('Bob'), findsNothing);
    });

    testWidgets('picking a chat returns it with the edited message and '
        'is remembered as recent', (tester) async {
      (Room, SharedContent)? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDampTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showShareTarget(
                context,
                client,
                SharedContent(
                  files: [AttachmentSource.bytes('notes.txt', Uint8List(4))],
                  text: 'look',
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('notes.txt'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'look'),
        'look at this',
      );
      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();
      expect(picked?.$1.id, dm.id);
      expect(picked?.$2.text, 'look at this');
      expect(picked?.$2.files.map((f) => f.name), ['notes.txt']);

      // Next time Bob is listed under Recent.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(find.text('RECENT'), findsOneWidget);
      final recentY = tester.getTopLeft(find.text('RECENT')).dy;
      final allY = tester.getTopLeft(find.text('ALL CHATS')).dy;
      final bobY = tester.getTopLeft(find.text('Bob')).dy;
      expect(bobY, greaterThan(recentY));
      expect(bobY, lessThan(allY));
      expect(alpha.id, isNotEmpty);
    });
  });
}
