import 'package:dampchat/home/room_list_filter.dart';
import 'package:dampchat/home/room_list_panel.dart';
import 'package:dampchat/inbox/inbox.dart';
import 'package:dampchat/settings/appearance_settings.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Client client;
  late Room space, inSpace, dm, fav, unread, plain;

  void state(
    Room room,
    String type,
    String key,
    Map<String, Object?> content,
  ) =>
      // ignore: invalid_use_of_internal_member
      room.setState(
        Event(
          type: type,
          stateKey: key,
          content: content,
          eventId: '\$${room.id}$type$key',
          senderId: '@me:x',
          originServerTs: DateTime(2026, 12, 10),
          room: room,
        ),
      );

  setUpAll(() async {
    sqfliteFfiInit();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    client = Client(
      'test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
      ),
    );
    Room room(String id, {int notifications = 0}) {
      final r = Room(
        id: id,
        client: client,
        membership: Membership.join,
        notificationCount: notifications,
      );
      client.rooms.add(r);
      return r;
    }

    space = room('!space:x');
    state(space, EventTypes.RoomCreate, '', {'type': 'm.space'});
    inSpace = room('!inspace:x');
    state(space, EventTypes.SpaceChild, inSpace.id, {
      'via': ['x'],
    });
    dm = room('!dm:x');
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        '@bob:x': [dm.id],
      },
    );
    fav = room('!fav:x');
    fav.roomAccountData['m.tag'] = BasicEvent(
      type: 'm.tag',
      content: {
        'tags': {'m.favourite': {}},
      },
    );
    unread = room('!unread:x', notifications: 2);
    plain = room('!plain:x');
    state(space, EventTypes.RoomName, '', {'name': 'Gaming'});
    Inbox.of(client);
  });

  Set<String> ids(RoomListFilter f) => {for (final r in f.rooms(client)) r.id};

  test('All lists every room and chat but no spaces', () {
    expect(ids(RoomListFilter.all), {
      inSpace.id,
      dm.id,
      fav.id,
      unread.id,
      plain.id,
    });
  });

  test('each filter keeps its slice', () {
    expect(ids(RoomListFilter.unread), {unread.id});
    expect(ids(RoomListFilter.favourites), {fav.id});
    expect(ids(RoomListFilter.dms), {dm.id});
    expect(ids(RoomListFilter.space(space.id)), {inSpace.id});
  });

  test('a space that is gone falls back to everything', () {
    const gone = RoomListFilter.space('!gone:x');
    expect(gone.spaceIn(client), isNull);
    expect(ids(gone), ids(RoomListFilter.all));
    expect(gone.label(client), 'All chats');
  });

  test('filters round-trip through their saved form', () {
    for (final f in [
      RoomListFilter.all,
      RoomListFilter.unread,
      RoomListFilter.favourites,
      RoomListFilter.dms,
      const RoomListFilter.space('!s:x'),
    ]) {
      expect(RoomListFilter.decode(f.encode()), f);
    }
    expect(RoomListFilter.decode(null), RoomListFilter.all);
    expect(RoomListFilter.decode('nonsense'), RoomListFilter.all);
    expect(RoomListFilter.decode('space:'), RoomListFilter.all);
  });

  test('the picked filter is remembered', () async {
    await RoomListFilters.set(RoomListFilter.dms);
    expect(RoomListFilters.filter.value, RoomListFilter.dms);
  });

  group('all-chats room list', () {
    Widget panel() => MaterialApp(
      theme: buildDampTheme(Brightness.dark),
      home: Scaffold(
        body: SizedBox(
          width: 340,
          height: 800,
          child: RoomListPanel(
            client: client,
            spaceId: null,
            selectedRoomId: null,
            onOpen: (_) {},
            onOpenThread: (_, _) {},
            onNewChat: () {},
            onOpenSettings: () {},
            onSearch: () {},
            onInbox: () {},
            onSelectSpace: (_) {},
            onLeft: (_) {},
          ),
        ),
      ),
    );

    testWidgets('lists everything with filters and space tags', (t) async {
      await t.runAsync(() async {
        // Let the saved values load first, so they don't land on top.
        AppearancePrefs.allChats;
        AppearancePrefs.showSpaceTags;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await AppearancePrefs.setAllChats(true);
        await AppearancePrefs.setShowSpaceTags(true);
        await RoomListFilters.set(RoomListFilter.all);
      });
      await t.pumpWidget(panel());
      expect(find.text('All chats'), findsOneWidget);
      expect(find.byType(RoomTile), findsNWidgets(5));
      for (final label in ['All', 'Unread', 'Favourites', 'DMs', 'Spaces']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // Only the room in the space is tagged.
      expect(find.byType(SpaceStackedAvatar), findsOneWidget);

      await t.tap(find.text('Unread'));
      await t.pump();
      expect(find.byType(RoomTile), findsOneWidget);
      expect(RoomListFilters.filter.value, RoomListFilter.unread);

      await t.runAsync(() => AppearancePrefs.setShowSpaceTags(false));
      await t.tap(find.text('All'));
      await t.pump();
      expect(find.byType(SpaceStackedAvatar), findsNothing);

      // Picking the space narrows the list and the header names it.
      await t.tap(find.text('Spaces'));
      await t.pumpAndSettle();
      await t.tap(find.text('Gaming').last);
      await t.pumpAndSettle();
      expect(RoomListFilters.filter.value, RoomListFilter.space(space.id));
      expect(find.byType(RoomTile), findsOneWidget);
      expect(t.takeException(), isNull);
      // Let the DM row's presence lookup finish before the test ends.
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
    });
  });
}
