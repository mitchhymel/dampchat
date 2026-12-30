import 'dart:convert';

import 'package:dampchat/lists/list_state.dart';
import 'package:dampchat/lists/lists_page.dart';
import 'package:dampchat/lists/room_lists.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/widgets/side_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _roomId = '!r:x';
const _create = r'$create';

/// A room's list events as the server keeps them, shared by several
/// people's apps.
class _Server {
  final events = <MatrixEvent>[];
  final people = <_Person>[];
  final _txids = <String, String>{};
  int now = DateTime(2026, 12).millisecondsSinceEpoch;
  int fetches = 0;

  /// Only events from here on are readable by the named user.
  final readableFrom = <String, int>{};

  String post(String sender, String txid, Map<String, Object?> content) {
    final known = _txids['$sender|$txid'];
    if (known != null) return known;
    final id = '\$e${events.length}'.padRight(12, 'x');
    _txids['$sender|$txid'] = id;
    final event = MatrixEvent(
      type: listsEventType,
      content: jsonDecode(jsonEncode(content)) as Map<String, Object?>,
      senderId: sender,
      eventId: id,
      roomId: _roomId,
      originServerTs: DateTime.fromMillisecondsSinceEpoch(now += 1000),
    );
    events.add(event);
    for (final p in people) {
      if (p.online) p.receive(as(p, events.length - 1));
    }
    return id;
  }

  /// The event as [p] gets it: undecryptable before they had the keys.
  MatrixEvent as(_Person p, int i) {
    final e = events[i];
    if (i >= (readableFrom[p.id] ?? 0)) return e;
    return MatrixEvent(
      type: EventTypes.Encrypted,
      content: {
        'algorithm': 'm.megolm.v1.aes-sha2',
        'm.relates_to': e.content['m.relates_to'],
      },
      senderId: e.senderId,
      eventId: e.eventId,
      roomId: _roomId,
      originServerTs: e.originServerTs,
    );
  }

  List<Map<String, Object?>> ofKind(String kind) => [
    for (final e in events)
      if (e.content['kind'] == kind) e.content,
  ];
}

class _Person {
  final String id;
  final _Server server;
  late final Client client;
  late final Room room;
  late ListsHub hub;
  bool online = true;

  _Person(this.id, this.server);

  static Future<_Person> join(
    _Server server,
    String id, {
    String visibility = 'shared',
  }) async {
    final p = _Person(id, server);
    p.client = Client(
      id,
      database: await MatrixSdkDatabase.init(
        id,
        database: await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        ),
      ),
    );
    // ignore: invalid_use_of_internal_member
    p.client.userID = id;
    p.room = Room(id: _roomId, client: p.client, membership: Membership.join);
    p.client.rooms.add(p.room);
    void state(String type, Map<String, Object?> content, String eventId) =>
        // ignore: invalid_use_of_internal_member
        p.room.setState(
          Event(
            type: type,
            content: content,
            senderId: '@ann:x',
            stateKey: '',
            eventId: eventId,
            originServerTs: DateTime(2026),
            room: p.room,
          ),
        );
    state(EventTypes.RoomCreate, {}, _create);
    state(EventTypes.HistoryVisibility, {
      'history_visibility': visibility,
    }, r'$vis');
    p.open();
    server.people.add(p);
    return p;
  }

  void open() => hub = ListsHub(
    client,
    answerDelay: const Duration(milliseconds: 5),
    saveDelay: const Duration(milliseconds: 1),
    fetch: (room, anchor, from) async {
      expect(anchor, _create);
      if (!online) throw Exception('offline');
      server.fetches++;
      final end = from == null ? server.events.length : int.parse(from);
      final start = end - 10 < 0 ? 0 : end - 10;
      return (
        events: [for (var i = end - 1; i >= start; i--) server.as(this, i)],
        next: start == 0 ? null : '$start',
      );
    },
    send: (room, content, txid) async {
      if (!online) throw Exception('offline');
      return server.post(id, txid, content);
    },
  );

  RoomLists get lists => hub.room(room);

  void receive(MatrixEvent e) =>
      client.onTimelineEvent.add(Event.fromMatrixEvent(e, room));

  void sawJoin() => client.onTimelineEvent.add(
    Event(
      type: EventTypes.RoomMember,
      content: {'membership': 'join'},
      senderId: '@new:x',
      stateKey: '@new:x',
      eventId: r'$join',
      originServerTs: DateTime.fromMillisecondsSinceEpoch(server.now += 1000),
      room: room,
    ),
  );

  /// "Groceries: Milk, [Eggs]" with checked items in brackets.
  List<String> get shown => [
    for (final l in lists.lists)
      '${l.name}: ${l.items.map((i) => i.checked ? '[${i.text}]' : i.text).join(', ')}',
  ];
}

Future<void> _settle([int ms = 80]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  sqfliteFfiInit();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('ListsState', () {
    Map<String, Object?> item(String id, Map<String, Object?> f) => {
      'l': {
        'items': {id: f},
      },
    };
    final changes = <(Map<String, Object?>, Stamp)>[
      (
        {
          'l': {'name': 'A', 'removed': false},
        },
        const Stamp(1, 'a'),
      ),
      (
        item('m', {'text': 'Milk', 'removed': false, 'order': 1}),
        const Stamp(2, 'a'),
      ),
      (item('m', {'checked': true}), const Stamp(3, 'a')),
      (item('m', {'checked': false}), const Stamp(3, 'b')),
      (item('m', {'text': 'Oat milk'}), const Stamp(4, 'a')),
      (
        item('e', {'text': 'Eggs', 'removed': false, 'order': 2}),
        const Stamp(5, 'a'),
      ),
      (item('e', {'removed': true}), const Stamp(6, 'a')),
      (item('e', {'text': 'Eggs x12'}), const Stamp(7, 'a')),
    ];
    String read(ListsState s) => jsonEncode([
      for (final l in s.view())
        [
          l.name,
          for (final i in l.items) [i.text, i.checked],
        ],
    ]);

    test('order of arrival does not matter; the later change wins', () {
      const want = '[["A",["Oat milk",false]]]';
      for (var shift = 0; shift < changes.length; shift++) {
        final s = ListsState();
        for (var i = 0; i < changes.length; i++) {
          final (patch, stamp) = changes[(i * 3 + shift) % changes.length];
          s.applyPatch(patch, stamp);
        }
        expect(read(s), want);
      }
    });

    test('a snapshot merges like the changes in it', () {
      final whole = ListsState();
      for (final (p, s) in changes) {
        whole.applyPatch(p, s);
      }
      final json = jsonDecode(
        jsonEncode(whole.toSnapshot(DateTime.fromMillisecondsSinceEpoch(10))),
      );
      final other = ListsState()
        ..applyPatch(item('m', {'text': 'Soy milk'}), const Stamp(9, 'a'))
        ..applySnapshot(json, const Stamp(10, 'a'))
        // An old add of the removed item must not bring it back.
        ..applyPatch(changes[5].$1, changes[5].$2);
      expect(read(other), '[["A",["Soy milk",false]]]');
    });

    test('a snapshot with a clock in the future can be overruled', () {
      final s = ListsState()
        ..applySnapshot({
          'l': {
            'name': ['Stuck', 9000000000000000, 'z'],
            'removed': [false, 1, 'a'],
          },
        }, const Stamp(100, 'a'))
        ..applyPatch({
          'l': {'name': 'Fine'},
        }, const Stamp(101, 'a'));
      expect(s.view().single.name, 'Fine');
    });

    test('ignores nonsense', () {
      final s = ListsState();
      for (final junk in <Object?>[
        null,
        3,
        [],
        {'l': 4},
        {
          'l': {'name': 3, 'removed': 'no', 'items': 'x'},
        },
        {
          'l': {
            'items': {
              'a': 1,
              'b': {'order': double.nan, 'checked': 'yes'},
            },
          },
        },
      ]) {
        s.applyPatch(junk, const Stamp(1, 'a'));
        s.applySnapshot(junk, const Stamp(1, 'a'));
      }
      expect(s.isEmpty, isTrue);
    });

    test('splits big changes to fit in events, losing nothing', () {
      final big = <String, Object?>{
        for (var l = 0; l < 3; l++)
          'list$l': {
            'name': 'List $l',
            'removed': false,
            'items': {
              for (var i = 0; i < 400; i++)
                'i$l-$i': {
                  'text': 'Ünïcode thing number $i 🥛',
                  'removed': false,
                  'order': i,
                },
            },
          },
      };
      final pieces = ListsState.split(big);
      expect(pieces.length, greaterThan(2));
      final a = ListsState()..applyPatch(big, const Stamp(1, 'a'));
      final b = ListsState();
      for (final p in pieces.reversed) {
        expect(utf8.encode(jsonEncode(p)).length, lessThanOrEqualTo(37000));
        b.applyPatch(p, const Stamp(1, 'a'));
      }
      expect(read(b), read(a));
    });
  });

  group('RoomLists', () {
    test('two people share and edit the same list', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      final bob = await _Person.join(server, '@bob:x');
      await ann.lists.load();
      final id = ann.lists.createList('Groceries');
      ann.lists.addItems(id, ['Milk', ' ', 'Eggs']);
      // Shown at once, before it's saved.
      expect(ann.shown, ['Groceries: Milk, Eggs']);
      await _settle();
      // Made together, sent together.
      expect(server.events, hasLength(1));
      expect(server.events.single.content['first'], isTrue);

      await bob.lists.load();
      expect(bob.shown, ['Groceries: Milk, Eggs']);
      final eggs = bob.lists.list(id)!.items[1];
      bob.lists.setChecked(id, [eggs.id], true);
      bob.lists.addItems(id, ['Bread']);
      await _settle();
      expect(ann.shown, ['Groceries: Milk, [Eggs], Bread']);

      ann.lists.removeItems(id, [ann.lists.list(id)!.items[0].id]);
      ann.lists.setChecked(id, [eggs.id], false);
      await _settle();
      expect(bob.shown, ['Groceries: Eggs, Bread']);
      expect(server.events[1].content.containsKey('first'), isFalse);

      bob.lists.removeList(id);
      await _settle();
      expect(ann.shown, isEmpty);
    });

    test('list events are marked as edits so they never notify', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      ann.lists.createList('A');
      await _settle();
      expect(server.events.single.content['m.relates_to'], {
        'rel_type': 'm.replace',
        'event_id': _create,
      });
      expect(
        isListsEvent(Event.fromMatrixEvent(server.events.single, ann.room)),
        isTrue,
      );
    });

    test('changes made offline survive a restart and are sent once', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      final id = ann.lists.createList('Trip');
      await _settle();
      await Future<void>.delayed(const Duration(milliseconds: 1100)); // cache
      ann.online = false;
      ann.lists.addItems(id, ['Tent']);
      await _settle();
      expect(ann.lists.saveProblem, isNotNull);
      expect(server.events, hasLength(1));

      // The app closes and opens again, still offline: both are there.
      ann.hub.dispose();
      ann.open();
      await ann.hub.ready;
      await _settle();
      expect(ann.shown, ['Trip: Tent']);

      ann.online = true;
      await ann.lists.load();
      await _settle();
      expect(server.events, hasLength(2));
      expect(ann.lists.saveProblem, isNull);
      expect(ann.shown, ['Trip: Tent']);
    });

    test('someone who joins later gets the lists', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      final bob = await _Person.join(server, '@bob:x');
      ann.lists.addItems(ann.lists.createList('Groceries'), ['Milk']);
      await _settle();
      await bob.lists.load();

      // Cat can't decrypt what was sent before. Nobody noticed the join.
      server.readableFrom['@cat:x'] = server.events.length;
      final cat = await _Person.join(server, '@cat:x');
      await cat.lists.load();
      expect(cat.shown, isEmpty);
      expect(cat.lists.missingChanges, isTrue);

      await cat.lists.askForMissing();
      await cat.lists.askForMissing();
      await _settle(200);
      expect(server.ofKind('request'), hasLength(1));
      expect(server.ofKind('snapshot'), isNotEmpty);
      expect(cat.shown, ['Groceries: Milk']);
      expect(cat.lists.missingChanges, isFalse);

      // And can edit from there.
      final list = cat.lists.lists.single;
      cat.lists.setChecked(list.id, [list.items.single.id], true);
      await _settle();
      expect(ann.shown, ['Groceries: [Milk]']);
    });

    test('a request is answered by an app that never opened them', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      ann.lists.createList('Groceries');
      await _settle();
      ann.online = false;
      final bob = await _Person.join(server, '@bob:x');
      server.readableFrom['@cat:x'] = server.events.length;
      final cat = await _Person.join(server, '@cat:x');
      await cat.lists.askForMissing();
      await _settle(200);
      expect(cat.shown, ['Groceries: ']);
      expect(server.ofKind('snapshot'), hasLength(1));
      expect(bob.shown, ['Groceries: ']);
    });

    test('joining is answered without being asked', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x', visibility: 'joined');
      ann.lists.createList('Groceries');
      await _settle();
      ann.sawJoin();
      await _settle(200);
      expect(server.ofKind('snapshot'), hasLength(1));
    });

    test('a newcomer to a room with a hidden past never claims it', () async {
      final server = _Server();
      final cat = await _Person.join(server, '@cat:x', visibility: 'joined');
      cat.lists.createList('Mine');
      await _settle();
      expect(server.events.single.content.containsKey('first'), isFalse);
      cat.sawJoin();
      await _settle(400);
      expect(server.ofKind('snapshot').single.containsKey('base'), isFalse);
    });

    test('long histories are cut short by a snapshot', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      final id = ann.lists.createList('Counter');
      ann.lists.addItems(id, ['x']);
      await _settle();
      final item = ann.lists.list(id)!.items.single.id;
      for (var i = 0; i < RoomLists.compactAfter + 5; i++) {
        ann.lists.setItemText(id, item, 'n$i');
        await _settle(4);
      }
      await _settle();
      expect(server.ofKind('snapshot'), hasLength(1));

      final bob = await _Person.join(server, '@bob:x');
      server.fetches = 0;
      await bob.lists.load();
      expect(bob.shown, ann.shown);
      expect(server.fetches, lessThan(4));
    });

    test('signing out deletes what was saved', () async {
      final server = _Server();
      final ann = await _Person.join(server, '@ann:x');
      ann.lists.createList('Secret');
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      final prefs = SharedPreferencesAsync();
      expect(await prefs.getKeys(), isNotEmpty);
      ann.client.onLoginStateChanged.add(LoginState.loggedOut);
      await _settle();
      expect(await prefs.getKeys(), isEmpty);
    });
  });

  testWidgets('make a list, add, check, edit and remove', (tester) async {
    final server = _Server();
    late _Person ann;
    await tester.runAsync(() async {
      ann = await _Person.join(server, '@ann:x');
      ListsHub.use(ann.hub);
      await ann.lists.load();
    });
    final lists = ann.lists;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: ListsPage(room: ann.room),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('New list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Groceries');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing on this list yet.'), findsOneWidget);

    Finder field() => find.byType(TextField).last;
    // Enter on a keyboard, with the cursor in the middle.
    await tester.enterText(field(), 'Milk');
    await tester.enterText(field(), 'Mi\nlk');
    await tester.pump();
    // Several pasted lines.
    await tester.enterText(field(), 'Eggs\nBread\n');
    await tester.pump();
    expect(lists.lists.single.items.map((i) => i.text), [
      'Milk',
      'Eggs',
      'Bread',
    ]);

    await tester.tap(find.text('Eggs'));
    await tester.pump();
    expect(find.text('Checked (1)'), findsOneWidget);
    expect(lists.lists.single.items[1].checked, isTrue);

    await tester.tap(find.byTooltip('Edit').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Oat milk'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Oat milk'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Oat milk'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    ann.hub.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a list made from the + menu opens in the Lists page', (
    tester,
  ) async {
    final server = _Server();
    late _Person ann;
    await tester.runAsync(() async {
      ann = await _Person.join(server, '@ann:x');
      ListsHub.use(ann.hub);
      await ann.lists.load();
    });
    ann.lists.toOpen.value = ann.lists.createList('Groceries');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: ListsPage(room: ann.room),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Groceries'), findsOneWidget);

    // Another one, while that's open: Back goes to all lists.
    ann.lists.toOpen.value = ann.lists.createList('Trip');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Trip'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('New list'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    ann.hub.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a panel with pages leaves the chat to screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            const Text('chat'),
            Expanded(
              child: SidePanelNavigator(
                page: (_) => const Scaffold(body: Text('panel')),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('chat'), findsOne);
    expect(find.semantics.byLabel('panel'), findsOne);
    handle.dispose();
  });
}
