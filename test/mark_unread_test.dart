import 'package:dampchat/messages/mark_unread.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Client client;
  late Room room;
  setUpAll(() async {
    sqfliteFfiInit();
    client = Client(
      'test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
      ),
    );
    room = Room(id: '!r:localhost', client: client);
  });

  Event message(String id, {EventStatus status = EventStatus.synced}) => Event(
    type: EventTypes.Message,
    eventId: id,
    senderId: '@bob:localhost',
    originServerTs: DateTime(2026, 12, 10),
    content: {'msgtype': 'm.text', 'body': id},
    room: room,
    status: status,
  );

  test('the read marker goes on the synced event just before', () {
    // Newest first.
    final events = [
      message('\$c'),
      message('\$b'),
      message('\$pending', status: EventStatus.sending),
      message('\$a'),
    ];
    final timeline = Timeline(
      room: room,
      chunk: TimelineChunk(events: events),
    );
    expect(eventBefore(timeline, events[0]), '\$b');
    expect(eventBefore(timeline, events[1]), '\$a');
    expect(eventBefore(timeline, events[3]), isNull);
    expect(eventBefore(timeline, message('\$missing')), isNull);
  });

  test('the unread message only counts while the room is flagged', () {
    room.roomAccountData[unreadFromType] = BasicEvent(
      type: unreadFromType,
      content: {'event_id': '\$b'},
    );
    expect(unreadFromEventId(room), isNull);
    room.roomAccountData['m.marked_unread'] = BasicEvent(
      type: 'm.marked_unread',
      content: {'unread': true},
    );
    expect(unreadFromEventId(room), '\$b');
    room.roomAccountData[unreadFromType] = BasicEvent(
      type: unreadFromType,
      content: {},
    );
    expect(unreadFromEventId(room), isNull);
  });
}
