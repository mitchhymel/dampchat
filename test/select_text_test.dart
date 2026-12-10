// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages
// ignore_for_file: implementation_imports

import 'package:dampchat/messages/message_row.dart';
import 'package:dampchat/messages/select_text.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;

  setUpAll(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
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

  Event event(Map<String, Object?> content) => Event.fromJson({
    'type': 'm.room.message',
    'event_id': '\$e',
    'room_id': '!r:localhost',
    'sender': '@bob:localhost',
    'origin_server_ts': 1765212192000,
    'content': content,
  }, room);

  test('offered for text and captions, not bare media or big emoji', () {
    expect(canSelectText(event({'msgtype': 'm.text', 'body': 'hi'})), isTrue);
    expect(
      canSelectText(
        event({
          'msgtype': 'm.image',
          'body': 'look at this',
          'filename': 'a.png',
          'url': 'mxc://x/y',
        }),
      ),
      isTrue,
    );
    expect(
      canSelectText(
        event({'msgtype': 'm.image', 'body': 'a.png', 'url': 'mxc://x/y'}),
      ),
      isFalse,
    );
    expect(canSelectText(event({'msgtype': 'm.text', 'body': '👍'})), isFalse);
  });

  testWidgets('opens with the text selected and the copy toolbar showing', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final e = event({
      'msgtype': 'm.text',
      'body': 'hello there **world**',
      'format': 'org.matrix.custom.html',
      'formatted_body': 'hello there <b>world</b>',
    });
    final scope = MessageListScope(
      timeline: Timeline(
        room: room,
        chunk: TimelineChunk(events: [e]),
      ),
      onReply: (_) {},
      onOpenThread: null,
      onJumpTo: (_) {},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showSelectText(context, e, scope),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Select text'), findsOneWidget);
    // The platform text toolbar (Copy, Select all) is up because all text
    // was selected on open.
    expect(find.text('Copy'), findsOneWidget);
  });
}
