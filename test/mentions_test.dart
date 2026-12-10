import 'package:dampchat/formatting/send_formatted.dart';
import 'package:dampchat/widgets/mention_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;

  // ignore: invalid_use_of_internal_member
  void member(String id, String? name) => room.setState(
    Event(
      type: EventTypes.RoomMember,
      stateKey: id,
      senderId: id,
      eventId: '\$$id',
      originServerTs: DateTime(2026),
      room: room,
      content: {'membership': 'join', 'displayname': ?name},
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
    // No display name: shown (and autocompleted) as "dana".
    member('@dana:localhost', null);
  });

  test('filters by name, word and id', () {
    expect(matchMentions(room, '').length, 5);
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

  List<String>? userIds(Map<String, Object?> content) =>
      (content['m.mentions'] as Map?)?['user_ids'] as List<String>?;

  test('typed @name matches regardless of case', () {
    final content = formattedContent(room, 'hey @alice what is up');
    expect(userIds(content), ['@alice:localhost']);
    expect(
      content['formatted_body'],
      contains('<a href="https://matrix.to/#/@alice:localhost">@Alice</a>'),
    );
  });

  test('typed @localpart of a member without a display name', () {
    final content = formattedContent(room, '@dana hi');
    expect(userIds(content), ['@dana:localhost']);
    expect(
      content['formatted_body'],
      contains('https://matrix.to/#/@dana:localhost'),
    );
  });

  test('typed @localpart of a member with a different display name', () {
    final content = formattedContent(room, 'thanks @mitch!');
    expect(userIds(content), ['@mitch:localhost']);
    expect(content['formatted_body'], contains('>@Mitch Hymel</a>'));
  });

  test("possessive and punctuation still mention", () {
    expect(userIds(formattedContent(room, "@Alice's turn")), [
      '@alice:localhost',
    ]);
    expect(userIds(formattedContent(room, 'ok @dana.')), ['@dana:localhost']);
  });

  test('ambiguous or unknown names mention nobody', () {
    expect(resolveMention(room, '@[bob smith]'), isNull);
    expect(resolveMention(room, '@nobody'), isNull);
    expect(userIds(formattedContent(room, 'email me @ work')), isNull);
  });

  test('every option in the @ list resolves back to its member', () {
    for (final option in matchMentions(room, '')) {
      if (option.everyone) continue;
      expect(
        userIds(formattedContent(room, '${option.insert} hi')),
        [option.subtitle],
        reason: option.insert,
      );
    }
  });

  test('a mention typed exactly like its pill still sends the pill', () {
    // The @ list inserts `@Alice` for a member named Alice; the pill reads
    // the same, so the plain and formatted text match.
    final content = formattedContent(room, '@Alice');
    expect(userIds(content), ['@alice:localhost']);
    expect(content['format'], 'org.matrix.custom.html');
    expect(
      content['formatted_body'],
      '<a href="https://matrix.to/#/@alice:localhost">@Alice</a>',
    );
  });
}
