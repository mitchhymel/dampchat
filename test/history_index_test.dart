import 'dart:io';

import 'package:dampchat/search/index/history_index.dart';
import 'package:dampchat/search/index/history_store.dart';
import 'package:dampchat/search/message_search.dart';
import 'package:dampchat/search/search_filters.dart';
import 'package:dampchat/settings/search_settings.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _day = 24 * 60 * 60 * 1000;
final _t0 = DateTime(2026, 3, 1, 12).millisecondsSinceEpoch;

Map<String, Object?> _msg(
  String id,
  String body, {
  int day = 0,
  String sender = '@alice:x',
  String room = '!r:x',
}) => {
  'type': 'm.room.message',
  'event_id': id,
  'room_id': room,
  'sender': sender,
  'origin_server_ts': _t0 + day * _day,
  'content': {'msgtype': 'm.text', 'body': body},
};

Map<String, Object?> _edit(
  String id,
  String target,
  String body, {
  int day = 0,
  String sender = '@alice:x',
}) => {
  'type': 'm.room.message',
  'event_id': id,
  'room_id': '!r:x',
  'sender': sender,
  'origin_server_ts': _t0 + day * _day,
  'content': {
    'msgtype': 'm.text',
    'body': '* $body',
    'm.new_content': {'msgtype': 'm.text', 'body': body},
    'm.relates_to': {'rel_type': 'm.replace', 'event_id': target},
  },
};

Map<String, Object?> _encrypted(String id, {int day = 0}) => {
  'type': 'm.room.encrypted',
  'event_id': id,
  'room_id': '!r:x',
  'sender': '@alice:x',
  'origin_server_ts': _t0 + day * _day,
  'content': {
    'algorithm': 'm.megolm.v1.aes-sha2',
    'ciphertext': 'AwgA',
    'session_id': 's1',
    'device_id': 'D',
  },
};

void main() {
  sqfliteFfiInit();

  group('HistoryStore', () {
    late Client client;
    late Room room;
    late HistoryStore store;

    setUpAll(() async {
      client = Client(
        'test',
        database: await MatrixSdkDatabase.init(
          'test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
        ),
      );
      room = Room(id: '!r:x', client: client);
    });

    setUp(() async {
      store = await HistoryStore.open(
        await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        ),
      );
    });

    tearDown(() => store.db.close());

    Future<void> add(List<Map<String, Object?>> events) =>
        store.addEvents([for (final e in events) Event.fromJson(e, room)]);

    Future<List<String>> find(
      List<String> terms, {
      Set<String>? senders,
      DateTime? since,
      DateTime? before,
    }) async => [
      for (final m in await store.search(
        terms: terms,
        senders: senders,
        since: since,
        before: before,
      ))
        m.eventId,
    ];

    test('matches every term as a substring, newest first', () async {
      await add([
        _msg(r'$1', 'Pizza tonight?', day: 0),
        _msg(r'$2', 'no pizza for me', day: 1),
        _msg(r'$3', 'Tonight works', day: 2),
      ]);
      expect(await find(['pizza']), [r'$2', r'$1']);
      expect(await find(['pizza', 'tonight']), [r'$1']);
      expect(await find(['izz']), [r'$2', r'$1']);
      expect(await find([]), [r'$3', r'$2', r'$1']);
    });

    test('filters by sender and dates', () async {
      await add([
        _msg(r'$1', 'hello', day: 0),
        _msg(r'$2', 'hello', day: 5, sender: '@bob:x'),
        _msg(r'$3', 'hello', day: 10),
      ]);
      expect(await find(['hello'], senders: {'@bob:x'}), [r'$2']);
      final d5 = DateTime.fromMillisecondsSinceEpoch(_t0 + 5 * _day);
      expect(await find(['hello'], since: d5), [r'$3', r'$2']);
      expect(await find(['hello'], before: d5), [r'$1']);
    });

    test('an edit replaces the text, whichever arrives first', () async {
      // Read newest first: the edit comes before the original.
      await add([_edit(r'$e', r'$1', 'goodbye world', day: 1)]);
      expect(await find(['goodbye']), isEmpty);
      await add([_msg(r'$1', 'hello world')]);
      expect(await find(['goodbye']), [r'$1']);
      expect(await find(['hello']), isEmpty);
      final hit = (await store.search(terms: ['goodbye'])).single;
      expect(hit.editJson?['event_id'], r'$e');

      // Live: the original first, then an edit.
      await add([_msg(r'$2', 'first draft', day: 2)]);
      await add([_edit(r'$f', r'$2', 'final text', day: 3)]);
      expect(await find(['final']), [r'$2']);
      // An older edit read later from history doesn't win.
      await add([_edit(r'$g', r'$2', 'middle text', day: 2)]);
      expect(await find(['final']), [r'$2']);
      expect(await find(['middle']), isEmpty);
      // Re-reading the original keeps the edit.
      await add([_msg(r'$2', 'first draft', day: 2)]);
      expect(await find(['final']), [r'$2']);
    });

    test("someone else's edit is ignored", () async {
      await add([_msg(r'$1', 'mine')]);
      await add([_edit(r'$e', r'$1', 'hijacked', day: 1, sender: '@eve:x')]);
      expect(await find(['hijacked']), isEmpty);
      expect(await find(['mine']), [r'$1']);
    });

    test('redactions remove messages and their edits', () async {
      await add([_msg(r'$1', 'oops secret'), _msg(r'$2', 'fine')]);
      await add([
        {
          'type': 'm.room.redaction',
          'event_id': r'$r',
          'room_id': '!r:x',
          'sender': '@alice:x',
          'origin_server_ts': _t0 + _day,
          'redacts': r'$1',
          'content': {'redacts': r'$1'},
        },
      ]);
      expect(await find(['secret']), isEmpty);
      expect(await find([]), [r'$2']);

      // Redacting an edit brings back the original text.
      await add([_edit(r'$e', r'$2', 'changed', day: 2)]);
      expect(await find(['changed']), [r'$2']);
      await add([
        {
          'type': 'm.room.redaction',
          'event_id': r'$r2',
          'room_id': '!r:x',
          'sender': '@alice:x',
          'origin_server_ts': _t0 + 3 * _day,
          'content': {'redacts': r'$e'},
        },
      ]);
      expect(await find(['changed']), isEmpty);
      expect(await find(['fine']), [r'$2']);
    });

    test('undecrypted messages wait, then the decrypted copy wins', () async {
      await add([_encrypted(r'$x')]);
      expect(await find([]), isEmpty);
      expect((await store.stats()).undecrypted, 1);
      expect(await store.roomsWithUndecrypted(), ['!r:x']);
      // Seen encrypted again (re-read) doesn't undo a decrypted copy.
      await add([_msg(r'$x', 'now readable')]);
      await add([_encrypted(r'$x')]);
      expect(await find(['readable']), [r'$x']);
      final stats = await store.stats();
      expect(stats.messages, 1);
      expect(stats.undecrypted, 0);
    });

    test('rooms the user left are forgotten', () async {
      await add([_msg(r'$1', 'a')]);
      await store.addEvents([
        Event.fromJson(
          _msg(r'$2', 'b', room: '!gone:x'),
          Room(id: '!gone:x', client: client),
        ),
      ]);
      expect(await find([]), [r'$2', r'$1']);
      await store.saveProgress('!gone:x', const RoomProgress(done: true));
      await store.forgetRoomsExcept({'!r:x'});
      expect(await find([]), [r'$1']);
      expect((await store.allProgress()).keys, isEmpty);
    });
  });

  group('HistoryIndex', () {
    late Client client;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      client = Client(
        'testclient',
        httpClient: FakeMatrixApi(),
        database: await MatrixSdkDatabase.init(
          'testclient',
          database: await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          ),
        ),
      );
      FakeMatrixApi.client = client;
      await client.checkHomeserver(
        Uri.parse('https://fakeServer.notExisting'),
        checkWellKnown: false,
      );
      await client.init(
        newToken: 'abcd',
        newUserID: '@test:fakeServer.notExisting',
        newHomeserver: client.homeserver,
        newDeviceName: 'Test',
        newDeviceID: 'GHTYAJCE',
      );
      await client.abortSync();
    });

    tearDown(() => client.dispose(closeDatabase: true));

    /// A fake server: each room has [perRoom] messages, one a day, served
    /// newest first in pages.
    HistoryFetcher fakeHistory(int perRoom, {List<String>? requests}) =>
        (room, from, limit) async {
          requests?.add('${room.id} ${from ?? '-'}');
          final start = from == null ? 0 : int.parse(from);
          final events = [
            for (var i = start; i < perRoom && i < start + limit; i++)
              Event.fromJson(
                _msg(
                  '\$${room.id}-$i',
                  'message $i in ${room.id}',
                  day: -i,
                  room: room.id,
                ),
                room,
              ),
          ];
          final next = start + limit;
          return (events: events, end: next >= perRoom ? null : '$next');
        };

    Future<HistoryIndex> startIndex(
      HistoryFetcher fetch, {
      Future<Database> Function()? open,
    }) async {
      final index = HistoryIndex(
        client,
        openDatabase:
            open ??
            () => databaseFactoryFfi.openDatabase(
              inMemoryDatabasePath,
              options: OpenDatabaseOptions(singleInstance: false),
            ),
        fetch: fetch,
        pageGap: Duration.zero,
      );
      await index.start();
      return index;
    }

    Future<void> settle(HistoryIndex index) async {
      for (var i = 0; i < 500 && (index.running || !index.complete); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('reads every room back to its start', () async {
      final rooms = searchableRooms(client);
      expect(rooms, isNotEmpty);
      final index = await startIndex(fakeHistory(450));
      await settle(index);
      expect(index.complete, isTrue);
      expect(index.roomsDone, rooms.length);
      final stats = await index.store!.stats();
      expect(stats.messages, 450 * rooms.length);
      index.dispose();
    });

    test('search finds messages from the index, with dates', () async {
      final index = await startIndex(fakeHistory(450));
      await settle(index);
      final room = searchableRooms(client).first;
      final resolved = resolveSearch(
        client,
        'message 400 since:2025-01-01 until:2025-12-31',
      );
      final search = MessageSearch(client, resolved, index: index);
      for (var i = 0; i < 100 && search.loading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // Message 400 is 400 days before 2026-03-01: 2025-01-25.
      expect(
        search.hits.map((h) => h.event.eventId),
        contains('\$${room.id}-400'),
      );
      expect(
        search.hits.every((h) => h.event.originServerTs.year == 2025),
        isTrue,
      );
      search.dispose();
      index.dispose();
    });

    test('a restart only reads what is new', () async {
      final dir = await Directory.systemTemp.createTemp('history_index');
      final path = '${dir.path}/index.sqlite';
      Future<Database> open() => databaseFactoryFfi.openDatabase(path);
      final requests = <String>[];
      var index = await startIndex(
        fakeHistory(300, requests: requests),
        open: open,
      );
      await settle(index);
      await index.store!.db.close();
      index.dispose();
      expect(requests, isNotEmpty);

      // Only rooms with something newer than what was read get one look at
      // their newest page; nothing older is read again.
      requests.clear();
      index = await startIndex(
        fakeHistory(300, requests: requests),
        open: open,
      );
      await settle(index);
      expect(index.complete, isTrue);
      final newer = searchableRooms(client)
          .where(
            (r) =>
                (r.lastEvent?.originServerTs.millisecondsSinceEpoch ??
                    _t0 + 1) >
                _t0,
          )
          .map((r) => '${r.id} -');
      expect(requests, unorderedEquals(newer));
      expect(requests.length, lessThan(searchableRooms(client).length));
      expect((await index.store!.stats()).messages, greaterThan(0));
      await index.store!.db.close();
      index.dispose();
      await dir.delete(recursive: true);
    });

    test('deleting starts over', () async {
      final index = await startIndex(fakeHistory(50));
      await settle(index);
      expect((await index.store!.stats()).messages, greaterThan(0));
      await index.deleteAll();
      await settle(index);
      expect(index.complete, isTrue);
      expect(
        (await index.store!.stats()).messages,
        50 * searchableRooms(client).length,
      );
      index.dispose();
    });

    testWidgets('Settings › Search shows progress and storage', (tester) async {
      late HistoryIndex index;
      await tester.runAsync(() async {
        index = await startIndex(fakeHistory(120));
        await settle(index);
      });
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildDampTheme(Brightness.dark),
            home: SearchSettings(client: client, index: index),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      final rooms = searchableRooms(client).length;
      expect(find.text('All $rooms rooms are saved'), findsOneWidget);
      expect(find.text('Save message history on this device'), findsOneWidget);
      expect(find.text('Saved message history (for search)'), findsOneWidget);
      expect(find.textContaining('${120 * rooms} messages'), findsOneWidget);
      expect(find.text('Message cache'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      index.dispose();
    });
  });
}
