import 'package:dampchat/emotes/big_emoji.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Event _event(Room room, String body, [String? html]) => Event.fromJson({
  'type': 'm.room.message',
  'event_id': '\$e',
  'sender': '@bob:localhost',
  'origin_server_ts': 0,
  'content': {
    'msgtype': 'm.text',
    'body': body,
    if (html != null) ...{
      'format': 'org.matrix.custom.html',
      'formatted_body': html,
    },
  },
}, room);

int? count(String s) => emojiOnlyParts(s)?.length;

void main() {
  test('emoji-only text is split into emoji', () {
    expect(count('😀'), 1);
    expect(count(' 😀 🎉\n'), 2);
    expect(count('👍🏽'), 1);
    expect(count('👨‍👩‍👧‍👦'), 1);
    expect(count('🇺🇸🇯🇵'), 2);
    expect(count('❤️'), 1);
    expect(count('1️⃣'), 1);
    expect(count('🏴󠁧󠁢󠁳󠁣󠁴󠁿'), 1);
  });

  test('anything else is not emoji-only', () {
    expect(count('hi 😀'), isNull);
    expect(count('123'), isNull);
    expect(count('™'), isNull);
    expect(count(':)'), isNull);
  });

  group('messages', () {
    late Room room;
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

    test('custom emoji and Unicode emoji together are big', () {
      final parts = bigEmojiParts(
        _event(
          room,
          ':blob: 😀',
          '<img data-mx-emoticon src="mxc://x/y" alt=":blob:" height="32"> 😀',
        ),
      );
      expect(parts?.length, 2);
      expect(parts!.first.mxc, Uri.parse('mxc://x/y'));
      expect(parts.last.text, '😀');
    });

    test('formatting other than emoji stays normal size', () {
      expect(bigEmojiParts(_event(room, '**😀**', '<b>😀</b>')), isNull);
      expect(
        bigEmojiParts(_event(room, 'x', '<img src="mxc://x/y" alt="pic">')),
        isNull,
      );
    });

    test('too many emoji stay normal size', () {
      expect(bigEmojiParts(_event(room, '😀' * 10))?.length, 10);
      expect(bigEmojiParts(_event(room, '😀' * 11)), isNull);
    });
  });
}
