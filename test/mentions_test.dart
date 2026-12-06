import 'package:dampchat/formatting/send_formatted.dart';
import 'package:dampchat/widgets/mention_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;

  // ignore: invalid_use_of_internal_member
  void member(String id, String name) => room.setState(
    Event(
      type: EventTypes.RoomMember,
      stateKey: id,
      senderId: id,
      eventId: '\$$id',
      originServerTs: DateTime(2026),
      room: room,
      content: {'membership': 'join', 'displayname': name},
    ),
  );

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
    member('@alice:localhost', 'Alice');
    member('@mitch:localhost', 'Mitch Hymel');
    member('@bob:localhost', 'Bob Smith');
    member('@bob2:localhost', 'Bob Smith');
  });

  test('filters by name, word and id', () {
    expect(matchMentions(room, '').length, 4);
    expect(matchMentions(room, 'mi').map((m) => m.subtitle), [
      '@mitch:localhost',
    ]);
    // A later word in the name.
    expect(matchMentions(room, 'hym').single.title, 'Mitch Hymel');
    // The id, with or without the @.
    expect(matchMentions(room, 'bob2').single.subtitle, '@bob2:localhost');
    expect(matchMentions(room, 'zzz'), isEmpty);
  });

  test('inserted mention text becomes a pill and m.mentions', () {
    final mitch = matchMentions(room, 'mitch').single;
    expect(mitch.insert, '@[Mitch Hymel]');
    final content = formattedContent(room, 'hi ${mitch.insert} and @Alice!');
    expect(
      content['formatted_body'],
      contains('https://matrix.to/#/@mitch:localhost'),
    );
    expect(
      (content['m.mentions'] as Map)['user_ids'],
      unorderedEquals(['@mitch:localhost', '@alice:localhost']),
    );
  });

  test('two people with the same name mention the right one', () {
    final bob2 = matchMentions(
      room,
      'bob',
    ).firstWhere((m) => m.subtitle == '@bob2:localhost');
    expect(bob2.insert, startsWith('@[Bob Smith]#'));
    final content = formattedContent(room, '${bob2.insert} hey');
    expect((content['m.mentions'] as Map)['user_ids'], ['@bob2:localhost']);
  });

  test('@room mentions the whole room', () {
    final content = formattedContent(room, '@room meeting now');
    expect((content['m.mentions'] as Map)['room'], isTrue);
  });
}
