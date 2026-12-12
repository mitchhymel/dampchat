import 'package:dampchat/messages/room_events.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;
  var n = 0;

  setUpAll(() async {
    sqfliteFfiInit();
    final client = Client(
      'test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
      ),
    );
    room = Room(id: '!r:localhost', client: client);
  });

  Event ev(
    String type,
    Map<String, Object?> content, {
    String sender = '@alice:localhost',
    String stateKey = '',
    Map<String, Object?>? prev,
  }) => Event(
    type: type,
    content: content,
    senderId: sender,
    stateKey: stateKey,
    eventId: '\$e${n++}',
    originServerTs: DateTime(2026, 12, 12, 10),
    room: room,
    unsigned: prev == null ? null : {'prev_content': prev},
  );

  String? text(Event e) => describeRoomEvent(e)?.text;

  test('membership changes', () {
    expect(
      text(
        ev(EventTypes.RoomMember, {
          'membership': 'join',
          'displayname': 'Bob',
        }, stateKey: '@bob:localhost', sender: '@bob:localhost'),
      ),
      'Bob joined',
    );
    expect(
      text(
        ev(
          EventTypes.RoomMember,
          {'membership': 'join', 'displayname': 'Robert'},
          stateKey: '@bob:localhost',
          sender: '@bob:localhost',
          prev: {'membership': 'join', 'displayname': 'Bob'},
        ),
      ),
      'Bob changed their name to Robert',
    );
    // Same name and picture again: nothing to show.
    expect(
      text(
        ev(
          EventTypes.RoomMember,
          {'membership': 'join', 'displayname': 'Bob'},
          stateKey: '@bob:localhost',
          sender: '@bob:localhost',
          prev: {'membership': 'join', 'displayname': 'Bob'},
        ),
      ),
      isNull,
    );
    expect(
      text(
        ev(
          EventTypes.RoomMember,
          {'membership': 'leave', 'reason': 'spam'},
          stateKey: '@bob:localhost',
          prev: {'membership': 'join', 'displayname': 'Bob'},
        ),
      ),
      contains('removed Bob: “spam”'),
    );
    expect(
      text(
        ev(
          EventTypes.RoomMember,
          {'membership': 'leave'},
          stateKey: '@bob:localhost',
          sender: '@bob:localhost',
          prev: {'membership': 'invite', 'displayname': 'Bob'},
        ),
      ),
      'Bob declined the invite',
    );
    expect(
      text(
        ev(
          EventTypes.RoomMember,
          {'membership': 'ban'},
          stateKey: '@bob:localhost',
          prev: {'membership': 'join', 'displayname': 'Bob'},
        ),
      ),
      endsWith('banned Bob'),
    );
  });

  test('room name and topic', () {
    expect(
      text(ev(EventTypes.RoomName, {'name': 'Plans'})),
      endsWith('renamed the room to “Plans”'),
    );
    expect(
      text(ev(EventTypes.RoomTopic, {'topic': ''})),
      endsWith('removed the topic'),
    );
  });

  test('role changes name who got which role', () {
    final t = text(
      ev(
        EventTypes.RoomPowerLevels,
        {
          'users': {'@alice:localhost': 100, '@bob:localhost': 50},
        },
        prev: {
          'users': {'@alice:localhost': 100},
        },
      ),
    );
    expect(t, endsWith('made Bob a Moderator'));
    expect(
      text(
        ev(
          EventTypes.RoomPowerLevels,
          {
            'users': {'@alice:localhost': 100},
            'ban': 100,
          },
          prev: {
            'users': {'@alice:localhost': 100},
            'ban': 50,
          },
        ),
      ),
      endsWith('changed what each role can do'),
    );
  });

  test('pins', () {
    expect(
      text(
        ev(
          EventTypes.RoomPinnedEvents,
          {
            'pinned': [r'$a', r'$b'],
          },
          prev: {
            'pinned': [r'$a'],
          },
        ),
      ),
      endsWith('pinned a message'),
    );
  });

  test('messages are not room events', () {
    expect(
      isShownRoomEvent(
        ev(EventTypes.Message, {'msgtype': 'm.text', 'body': 'hi'}),
      ),
      isFalse,
    );
    expect(
      isShownRoomEvent(ev(EventTypes.Encryption, {'algorithm': 'x'})),
      isTrue,
    );
  });

  testWidgets('a run of room events folds into one line that opens', (
    tester,
  ) async {
    final events = [
      ev(EventTypes.RoomTopic, {'topic': 'Weekend'}),
      ev(EventTypes.RoomName, {'name': 'Plans'}),
      ev(EventTypes.Encryption, {'algorithm': 'x'}),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(body: RoomEventGroup(events: events)),
      ),
    );
    expect(find.textContaining('3 room events:'), findsOneWidget);
    expect(find.textContaining('and 1 more'), findsOneWidget);
    await tester.tap(find.textContaining('3 room events'));
    await tester.pump();
    expect(find.text('3 room events'), findsOneWidget);
    expect(find.textContaining('changed the topic to'), findsOneWidget);
  });
}
