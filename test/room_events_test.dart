import 'package:dampchat/messages/message_row.dart';
import 'package:dampchat/messages/room_event_sheet.dart';
import 'package:dampchat/messages/room_events.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/models/timeline_chunk.dart';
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

  MessageListScope scopeFor(List<Event> events) => MessageListScope(
    timeline: Timeline(
      room: room,
      chunk: TimelineChunk(events: events),
    ),
    onReply: (_) {},
    onOpenThread: null,
    onJumpTo: (_) {},
  );

  test('membership changes', () {
    expect(
      text(
        ev(
          EventTypes.RoomMember,
          {'membership': 'join', 'displayname': 'Bob'},
          stateKey: '@bob:localhost',
          sender: '@bob:localhost',
        ),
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
        home: Scaffold(
          body: RoomEventGroup(events: events, scope: scopeFor(events)),
        ),
      ),
    );
    expect(find.textContaining('3 room events:'), findsOneWidget);
    expect(find.textContaining('and 1 more'), findsOneWidget);
    await tester.tap(find.textContaining('3 room events'));
    await tester.pump();
    expect(find.text('3 room events'), findsOneWidget);
    expect(find.textContaining('changed the topic to'), findsOneWidget);
  });

  test('changes list each field before and after', () {
    final power = roomEventChanges(
      ev(
        EventTypes.RoomPowerLevels,
        {
          'users': {'@alice:localhost': 100, '@bob:localhost': 50},
          'ban': 100,
          'events': {EventTypes.RoomName: 50},
        },
        prev: {
          'users': {'@alice:localhost': 100},
          'ban': 50,
          'events': {EventTypes.RoomName: 50},
        },
      ),
    );
    final bob = power.singleWhere((c) => c.userId == '@bob:localhost');
    expect((bob.before, bob.after), ('Member', 'Moderator'));
    final ban = power.singleWhere((c) => c.label == 'Ban people');
    expect((ban.before, ban.after), ('Moderator', 'Admin'));
    expect(power.length, 2);

    final name = roomEventChanges(
      ev(EventTypes.RoomName, {'name': 'New'}, prev: {'name': 'Old'}),
    ).single;
    expect((name.label, name.before, name.after), ('Name', 'Old', 'New'));

    final first = roomEventChanges(ev(EventTypes.RoomTopic, {'topic': 'Hi'}))
        .single;
    expect(first.before, isNull);
  });

  testWidgets('tapping a room event opens its details', (tester) async {
    final e = ev(EventTypes.RoomName, {'name': 'New'}, prev: {'name': 'Old'});
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: RoomEventLine(event: e, scope: scopeFor([e])),
        ),
      ),
    );
    await tester.tap(find.textContaining('renamed the room'));
    await tester.pumpAndSettle();
    expect(find.text('WHAT CHANGED'), findsOneWidget);
    expect(find.text('View source'), findsOneWidget);
    expect(find.text('Copy link to event'), findsOneWidget);
    expect(find.text(e.eventId), findsOneWidget);
  });

  test('pinChanges lists newly pinned and unpinned ids', () {
    final p = pinChanges(
      ev(
        EventTypes.RoomPinnedEvents,
        {
          'pinned': [r'$a', r'$c', r'$d'],
        },
        prev: {
          'pinned': [r'$a', r'$b'],
        },
      ),
    );
    expect(p.added, [r'$d', r'$c']);
    expect(p.removed, [r'$b']);
  });

  testWidgets('a pin event offers to jump to the pinned message', (
    tester,
  ) async {
    final e = ev(
      EventTypes.RoomPinnedEvents,
      {
        'pinned': [r'$a', r'$new'],
      },
      prev: {
        'pinned': [r'$a'],
      },
    );
    String? jumped;
    final scope = MessageListScope(
      timeline: Timeline(
        room: room,
        chunk: TimelineChunk(events: [e]),
      ),
      onReply: (_) {},
      onOpenThread: null,
      onJumpTo: (id) => jumped = id,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: RoomEventLine(event: e, scope: scope),
        ),
      ),
    );
    await tester.tap(find.textContaining('pinned a message'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('PINNED MESSAGE'), findsOneWidget);
    await tester.ensureVisible(find.text('Jump to pinned message'));
    await tester.tap(find.text('Jump to pinned message'));
    await tester.pump(const Duration(seconds: 1));
    expect(jumped, r'$new');
  });

  test('pictureChange gives the old and new picture', () {
    final change = pictureChange(
      ev(
        EventTypes.RoomAvatar,
        {'url': 'mxc://x/new'},
        prev: {'url': 'mxc://x/old'},
      ),
    );
    expect(change, (Uri.parse('mxc://x/old'), Uri.parse('mxc://x/new')));
    expect(pictureChange(ev(EventTypes.RoomAvatar, {})), isNull);
    expect(
      pictureChange(
        ev(
          EventTypes.RoomMember,
          {'membership': 'join', 'avatar_url': 'mxc://x/a'},
          stateKey: '@bob:localhost',
          prev: {'membership': 'invite'},
        ),
      ),
      isNull,
    );
  });
}
