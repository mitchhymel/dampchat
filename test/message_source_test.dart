import 'dart:convert';

import 'package:dampchat/messages/message_source.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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

  final encrypted = {
    'type': 'm.room.encrypted',
    'event_id': '\$e',
    'room_id': '!r:localhost',
    'sender': '@bob:localhost',
    'origin_server_ts': 1765212192000,
    'content': {
      'algorithm': 'm.megolm.v1.aes-sha2',
      'ciphertext': 'AwgAEn...',
      'session_id': 's',
      'device_id': 'D',
    },
  };

  test('decrypted messages show both payloads', () {
    final event = Event.fromJson({
      ...encrypted,
      'type': 'm.room.message',
      'content': {'msgtype': 'm.text', 'body': 'hi'},
      'original_source': encrypted,
    }, room);
    final p = sourcePayloads(event);
    expect(p.map((e) => e.label), ['Decrypted', 'Encrypted']);
    final decrypted = jsonDecode(p[0].json) as Map;
    expect(decrypted['content'], {'msgtype': 'm.text', 'body': 'hi'});
    expect(decrypted.containsKey('original_source'), isFalse);
    expect(decrypted.containsKey('status'), isFalse);
    expect((jsonDecode(p[1].json) as Map)['type'], 'm.room.encrypted');
    expect(isEncrypted(event), isTrue);
  });

  test('unencrypted messages show one payload', () {
    final event = Event.fromJson({
      ...encrypted,
      'type': 'm.room.message',
      'content': {'msgtype': 'm.text', 'body': 'hi'},
    }, room);
    expect(sourcePayloads(event).map((e) => e.label), ['Event']);
    expect(isEncrypted(event), isFalse);
  });

  test('undecryptable messages show the encrypted event', () {
    final event = Event.fromJson(encrypted, room);
    expect(sourcePayloads(event).map((e) => e.label), ['Encrypted']);
    expect(isEncrypted(event), isTrue);
  });

  testWidgets('source view switches tabs and copies', (tester) async {
    final event = Event.fromJson({
      ...encrypted,
      'type': 'm.room.message',
      'content': {'msgtype': 'm.text', 'body': 'hi'},
      'original_source': encrypted,
    }, room);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 700,
              height: 500,
              child: MessageSourceView(event: event),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('"body": "hi"'), findsOneWidget);
    await tester.tap(find.text('Encrypted'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ciphertext'), findsOneWidget);
    await tester.tap(find.text('Copy').last);
    await tester.pump();
    await tester.pump();
    expect(copied, contains('ciphertext'));
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });
}
