import 'package:dampchat/formatting/send_formatted.dart';
import 'package:dampchat/messages/message_editing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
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

  const file = {
    'url': 'mxc://localhost/abc',
    'key': {'k': 'secret'},
  };
  final image = <String, Object?>{
    'msgtype': MessageTypes.Image,
    'body': 'old caption',
    'filename': 'cat.png',
    'format': 'org.matrix.custom.html',
    'formatted_body': '<b>old</b> caption',
    'file': file,
    'info': {'mimetype': 'image/png', 'w': 10, 'h': 10},
    'm.mentions': {
      'user_ids': ['@x:localhost'],
    },
  };

  test('changing a caption keeps the whole media content', () {
    final c = captionEditContent(room, image, MessageTypes.Image, '**new**');
    expect(c['msgtype'], MessageTypes.Image);
    expect(c['body'], '**new**');
    expect(c['filename'], 'cat.png');
    expect(c['file'], file);
    expect((c['info'] as Map)['mimetype'], 'image/png');
    expect(c['formatted_body'], '<strong>new</strong>');
    expect(c.containsKey('m.mentions'), isFalse);
  });

  test('removing a caption leaves body = filename and no formatting', () {
    final c = captionEditContent(room, image, MessageTypes.Image, '');
    expect(c['body'], 'cat.png');
    expect(c['filename'], 'cat.png');
    expect(c.containsKey('format'), isFalse);
    expect(c.containsKey('formatted_body'), isFalse);
    expect(c['file'], file);
  });

  test('adding a caption to a message without filename', () {
    final c = captionEditContent(
      room,
      {
        'msgtype': MessageTypes.File,
        'body': 'report.pdf',
        'url': 'mxc://localhost/pdf',
      },
      MessageTypes.File,
      'the report',
    );
    expect(c['filename'], 'report.pdf');
    expect(c['body'], 'the report');
    expect(c['url'], 'mxc://localhost/pdf');
    expect(c['msgtype'], MessageTypes.File);
  });

  test('media messages are caption edits', () {
    Event ev(String msgtype) => Event(
      type: EventTypes.Message,
      content: {'msgtype': msgtype, 'body': 'x'},
      senderId: '@me:localhost',
      eventId: '\$e',
      originServerTs: DateTime(2026),
      room: room,
    );
    for (final t in captionTypes) {
      expect(isCaptionEdit(ev(t)), isTrue);
    }
    expect(isCaptionEdit(ev(MessageTypes.Text)), isFalse);
    expect(editableText(ev(MessageTypes.Image)), '');
    expect(editableText(ev(MessageTypes.Text)), 'x');
  });
}
