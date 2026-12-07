// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages

import 'package:dampchat/home/room_list_panel.dart';
import 'package:dampchat/inbox/inbox.dart';
import 'package:dampchat/home/sidebar_prefs.dart';
import 'package:dampchat/home/sidebar_resize_handle.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The sidebar and a chat stand-in, laid out like the home page.
Widget _layout(double windowWidth) => MaterialApp(
  theme: buildDampTheme(Brightness.dark),
  home: Scaffold(
    body: ListenableBuilder(
      listenable: Listenable.merge([
        SidebarPrefs.width,
        SidebarPrefs.collapsed,
      ]),
      builder: (context, _) {
        final max = SidebarPrefs.maxFor(windowWidth);
        final width = SidebarPrefs.collapsed.value
            ? SidebarPrefs.railWidth
            : SidebarPrefs.width.value.clamp(SidebarPrefs.minWidth, max);
        return Row(
          children: [
            SizedBox(key: const Key('list'), width: width),
            SidebarResizeHandle(width: width, maxWidth: max),
            const Expanded(child: SizedBox()),
          ],
        );
      },
    ),
  ),
);

void main() {
  // SidebarPrefs keeps one store, so one in-memory backend for every test.
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();

  setUp(() {
    SidebarPrefs.width.value = SidebarPrefs.defaultWidth;
    SidebarPrefs.collapsed.value = false;
  });

  double listWidth(WidgetTester t) =>
      t.getSize(find.byKey(const Key('list'))).width;

  test('max width leaves the chat room', () {
    expect(SidebarPrefs.maxFor(2000), SidebarPrefs.maxWidth);
    expect(SidebarPrefs.maxFor(800), 420);
    expect(SidebarPrefs.maxFor(600), SidebarPrefs.minWidth);
    // The search panel takes its width from the list, not the chat.
    expect(SidebarPrefs.maxFor(1200, reserved: 381), 439);
    expect(SidebarPrefs.maxFor(1100, reserved: 381), 339);
  });

  testWidgets('dragging resizes within limits and saves', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_layout(1400));
    expect(listWidth(t), 340);

    final handle = find.byType(SidebarResizeHandle);
    await t.drag(handle, const Offset(100, 0));
    await t.pumpAndSettle();
    expect(listWidth(t), closeTo(440, 20));

    await t.drag(handle, const Offset(800, 0));
    await t.pumpAndSettle();
    expect(listWidth(t), SidebarPrefs.maxWidth);

    // A little under the minimum stays at the minimum.
    await t.drag(handle, const Offset(-290, 0));
    await t.pumpAndSettle();
    expect(listWidth(t), SidebarPrefs.minWidth);
    expect(SidebarPrefs.collapsed.value, isFalse);
    expect(
      await SharedPreferencesAsync().getDouble('sidebar.width'),
      SidebarPrefs.minWidth,
    );
  });

  testWidgets('dragging well past the minimum collapses, and back', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_layout(1400));

    final handle = find.byType(SidebarResizeHandle);
    await t.drag(handle, const Offset(-200, 0));
    await t.pumpAndSettle();
    expect(SidebarPrefs.collapsed.value, isTrue);
    expect(listWidth(t), SidebarPrefs.railWidth);
    expect(await SharedPreferencesAsync().getBool('sidebar.collapsed'), true);

    await t.drag(handle, const Offset(300, 0));
    await t.pumpAndSettle();
    expect(SidebarPrefs.collapsed.value, isFalse);
    expect(listWidth(t), greaterThanOrEqualTo(SidebarPrefs.minWidth));
  });

  testWidgets('double-click resets the width', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SidebarPrefs.width.value = 500;
    await t.pumpWidget(_layout(1400));
    expect(listWidth(t), 500);
    final handle = find.byType(SidebarResizeHandle);
    await t.tap(handle);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(listWidth(t), SidebarPrefs.defaultWidth);
  });

  group('collapsed room list', () {
    late Client client;

    setUpAll(() async {
      sqfliteFfiInit();
      client = Client(
        'test',
        database: await MatrixSdkDatabase.init(
          'test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
        ),
      );
      client.rooms.addAll([
        Room(
          id: '!a:localhost',
          client: client,
          membership: Membership.join,
          notificationCount: 3,
        ),
        Room(id: '!b:localhost', client: client, membership: Membership.join),
      ]);
      // The inbox badge starts the inbox; start it outside the widget
      // tests' fake clock so its loading doesn't leave timers behind.
      Inbox.of(client);
    });

    Widget panel({required bool collapsed, VoidCallback? onToggle}) =>
        MaterialApp(
          theme: buildDampTheme(Brightness.dark),
          home: Scaffold(
            body: SizedBox(
              width: collapsed ? SidebarPrefs.railWidth : 340,
              child: RoomListPanel(
                collapsed: collapsed,
                onToggleCollapsed: onToggle,
                client: client,
                spaceId: null,
                selectedRoomId: '!b:localhost',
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

    testWidgets('shows an avatar per room with badges and names', (t) async {
      var toggled = 0;
      await t.pumpWidget(panel(collapsed: true, onToggle: () => toggled++));
      expect(find.byType(RoomRailTile), findsNWidgets(2));
      expect(find.byType(RoomTile), findsNothing);
      expect(find.text('3'), findsOneWidget);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      await t.tap(find.byTooltip('Expand sidebar'));
      expect(toggled, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('space menu carries search on Home', (t) async {
      await t.pumpWidget(panel(collapsed: true));
      await t.tap(find.byType(PopupMenuButton<String>));
      await t.pumpAndSettle();
      expect(find.text('Search messages'), findsOneWidget);
      expect(find.text('Inbox'), findsOneWidget);
      // Home has no settings or threads.
      expect(find.text('Space settings'), findsNothing);
      expect(find.textContaining('threads in room list'), findsNothing);
    });

    testWidgets('phones get no collapse button', (t) async {
      await t.pumpWidget(panel(collapsed: true));
      expect(find.byTooltip('Expand sidebar'), findsNothing);
    });
  });
}
