import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../encryption/encryption_banner.dart';
import '../encryption/encryption_page.dart';
import '../inbox/inbox.dart';
import '../inbox/inbox_page.dart';
import '../notifications/notification_actions.dart';
import '../notifications/notification_service.dart';
import '../pages/room_page.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../shortcuts/key_labels.dart';
import '../shortcuts/quick_switcher.dart';
import '../shortcuts/shortcuts_help.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/new_chat_dialog.dart';
import 'member_panel.dart';
import 'room_list_panel.dart';
import 'sidebar_prefs.dart';
import 'sidebar_resize_handle.dart';
import 'spaces.dart';

/// Below this width the rail and room list move into a drawer.
const _narrowWidth = 700.0;

/// From this width the member list sits inline instead of in a drawer.
const _wideWidth = 1100.0;

/// The signed-in layout. Wide screens show the space rail, the selected
/// space's room list, the chat and the member list side by side. Phones show
/// the rail and room list as one screen, and a chat full screen over it.
class HomePage extends StatefulWidget {
  final Client client;

  const HomePage({required this.client, super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Null = Home.
  String? _spaceId;
  String? _roomId;
  bool _membersOpen = false;

  /// Last room opened in each space (null key = Home), so switching back
  /// lands where the user left off.
  final _lastRoom = <String?, String>{};

  /// A message to scroll to once its room is open (a search result).
  JumpRequest? _jump;
  String? _jumpRoomId;

  /// The last search from the room list, shown again next time.
  String _lastQuery = '';

  /// Search or the inbox shows as a panel right of the chat on wide
  /// layouts, so it stays while the user opens results one by one. The
  /// right side holds one of search, the inbox or the member list.
  bool _searchOpen = false;
  String _searchSeed = '';
  final _searchKey = GlobalKey<SearchPageState>();
  bool _inboxOpen = false;

  /// The open room's actions for keyboard shortcuts.
  final _roomKeys = RoomShortcutTarget();

  Client get client => widget.client;

  NotificationService get _notifications => NotificationService.instance;
  StreamSubscription<String>? _openRoomSub;

  @override
  void initState() {
    super.initState();
    // Tapping a notification opens its room.
    _openRoomSub = _notifications.openRoomRequests.listen(_openRoomById);
    _restoreLastSpace();
    SidebarPrefs.load();
    // Starts collecting mentions and replies for the inbox badge.
    Inbox.of(client);
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = _notifications.takePendingRoom();
      if (pending != null) _openRoomById(pending);
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _openRoomSub?.cancel();
    _notifications.activeRoomId = null;
    super.dispose();
  }

  String get _lastSpaceKey => 'home.lastSpace.${client.userID}';
  String get _lastRoomsKey => 'home.lastRooms.${client.userID}';

  /// Reopens the space the user had selected last time and, on wide
  /// layouts, the room they last had open in it. Phones stay on the list.
  Future<void> _restoreLastSpace() async {
    final store = SharedPreferencesAsync();
    String? spaceId;
    try {
      spaceId = await store.getString(_lastSpaceKey);
      final saved = await store.getString(_lastRoomsKey);
      if (saved != null) {
        final map = jsonDecode(saved) as Map<String, dynamic>;
        for (final e in map.entries) {
          if (e.value is! String) continue;
          // Rooms opened before the restore finished win.
          _lastRoom.putIfAbsent(
            e.key.isEmpty ? null : e.key,
            () => e.value as String,
          );
        }
      }
    } catch (e) {
      debugPrint('Could not read last space/room: $e');
    }
    if (!mounted || _spaceId != null || _roomId != null) return;

    if (spaceId != null) {
      try {
        // The first sync may not be in yet; wait for the space to show up.
        if (client.getRoomById(spaceId) == null) {
          await client.onSync.stream
              .firstWhere((_) => client.getRoomById(spaceId!) != null)
              .timeout(const Duration(seconds: 30));
        }
      } catch (_) {
        // It never appeared (left elsewhere): stay on Home.
        spaceId = null;
      }
      if (!mounted || _spaceId != null || _roomId != null) return;
      if (spaceId != null) setState(() => _spaceId = spaceId);
    }

    final roomId = _lastRoom[spaceId];
    if (roomId == null) return;
    bool joined() => client.getRoomById(roomId)?.membership == Membership.join;
    if (!joined()) {
      try {
        await client.onSync.stream
            .firstWhere((_) => joined())
            .timeout(const Duration(seconds: 15));
      } catch (_) {
        // Left or gone: forget it and keep showing the list.
        _setLastRoom(spaceId, null);
        return;
      }
    }
    // Only if the user hasn't picked something meanwhile.
    if (!mounted || _spaceId != spaceId || _roomId != null) return;
    if (MediaQuery.sizeOf(context).width < _narrowWidth) return;
    setState(() => _roomId = roomId);
  }

  void _rememberSpace(String? spaceId) {
    final store = SharedPreferencesAsync();
    (spaceId == null
            ? store.remove(_lastSpaceKey)
            : store.setString(_lastSpaceKey, spaceId))
        .catchError((Object e) => debugPrint('Could not save space: $e'));
  }

  /// Records [roomId] as the last room open in [spaceId] (null = Home;
  /// null room forgets it) and saves the map for the next launch.
  void _setLastRoom(String? spaceId, String? roomId) {
    if (roomId == null) {
      if (!_lastRoom.containsKey(spaceId)) return;
      _lastRoom.remove(spaceId);
    } else {
      if (_lastRoom[spaceId] == roomId) return;
      _lastRoom[spaceId] = roomId;
    }
    final json = jsonEncode({
      for (final e in _lastRoom.entries) e.key ?? '': e.value,
    });
    SharedPreferencesAsync()
        .setString(_lastRoomsKey, json)
        .catchError((Object e) => debugPrint('Could not save last room: $e'));
  }

  /// Opens search; from a room, limited to that room. Tapping a result
  /// opens its room at that message.
  Future<void> _openSearch({Room? room}) async {
    final query = room == null ? _lastQuery : roomSearchQuery(client, room);
    if (MediaQuery.sizeOf(context).width >= _wideWidth) {
      final panel = _searchKey.currentState;
      if (_searchOpen && panel != null) {
        // Already open: a room search swaps in that room's filter; a
        // global search keeps what's there.
        if (room != null) {
          panel.setQuery(query);
        } else {
          panel.focusField();
        }
        return;
      }
      setState(() {
        _searchSeed = query;
        _searchOpen = true;
        _membersOpen = false;
        _inboxOpen = false;
      });
      return;
    }
    final target = await openSearch(context, client, initialQuery: query);
    if (target == null || !mounted) return;
    if (room == null) _lastQuery = target.query;
    _openRoomById(target.roomId, eventId: target.eventId);
  }

  /// A result tapped in the search panel: the panel stays open.
  void _openSearchResult(SearchTarget target) {
    _lastQuery = target.query;
    _openRoomById(target.roomId, eventId: target.eventId);
  }

  void _closeSearch() {
    final panel = _searchKey.currentState;
    if (panel != null) _lastQuery = panel.query;
    setState(() => _searchOpen = false);
  }

  Widget _searchPanel() => SizedBox(
    width: searchPanelWidth,
    child: SearchPage(
      key: _searchKey,
      client: client,
      initialQuery: _searchSeed,
      onOpen: _openSearchResult,
      onClose: _closeSearch,
    ),
  );

  /// Opens the inbox: beside the chat on wide layouts (again to close it),
  /// full screen otherwise.
  Future<void> _openInbox() async {
    if (MediaQuery.sizeOf(context).width >= _wideWidth) {
      setState(() {
        _inboxOpen = !_inboxOpen;
        if (_inboxOpen) {
          _membersOpen = false;
          _searchOpen = false;
        }
      });
      return;
    }
    final item = await openInbox(context, client);
    if (item != null && mounted) _openInboxItem(item);
  }

  /// Opens an inbox message: its thread, or its room scrolled to it.
  Future<void> _openInboxItem(InboxItem item) async {
    final rootId = item.threadRootId;
    if (rootId == null) {
      _openRoomById(item.room.id, eventId: item.eventId);
      return;
    }
    Event? root;
    try {
      root = await item.room.getEventById(rootId);
    } catch (e) {
      debugPrint('Could not load thread root $rootId: $e');
    }
    if (!mounted) return;
    _openRoomById(
      item.room.id,
      jump: root == null ? JumpRequest(item.eventId) : JumpRequest.thread(root),
    );
  }

  void _openRoomById(String roomId, {String? eventId, JumpRequest? jump}) {
    _notifications.pendingRoomId = null;
    final room = client.getRoomById(roomId);
    if (room == null || !mounted) return;
    // Pop settings or a viewer that might be on top.
    Navigator.of(context).popUntil((route) => route.isFirst);
    final space = _spaceId == null ? null : client.getRoomById(_spaceId!);
    final inSpace =
        space != null && space.spaceChildren.any((c) => c.roomId == roomId);
    setState(() {
      if (!inSpace) _spaceId = null;
      _roomId = roomId;
      _setLastRoom(_spaceId, roomId);
      jump ??= eventId == null ? null : JumpRequest(eventId);
      if (jump != null) {
        _jump = jump;
        _jumpRoomId = roomId;
      }
    });
    _scaffoldKey.currentState?.closeDrawer();
    _scaffoldKey.currentState?.closeEndDrawer();
  }

  // ---- Keyboard shortcuts ------------------------------------------------

  /// App-wide shortcuts. Each returns false to let the key through.
  late final Map<SingleActivator, bool Function()> _bindings = {
    primaryShortcut(LogicalKeyboardKey.keyK): _quickSwitcherKey,
    primaryShortcut(LogicalKeyboardKey.slash): () {
      showShortcutsHelp(context);
      return true;
    },
    primaryShortcut(LogicalKeyboardKey.comma): () {
      _openSettings();
      return true;
    },
    primaryShortcut(LogicalKeyboardKey.keyF): () {
      final room = _roomId == null ? null : client.getRoomById(_roomId!);
      _openSearch(room: room);
      return true;
    },
    primaryShortcut(LogicalKeyboardKey.keyF, shift: true): () {
      _openSearch();
      return true;
    },
    const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
        _stepRoom(-1),
    const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
        _stepRoom(1),
    const SingleActivator(
      LogicalKeyboardKey.arrowUp,
      alt: true,
      shift: true,
    ): () =>
        _stepRoom(-1, unreadOnly: true),
    const SingleActivator(
      LogicalKeyboardKey.arrowDown,
      alt: true,
      shift: true,
    ): () =>
        _stepRoom(1, unreadOnly: true),
    primaryShortcut(LogicalKeyboardKey.keyI, shift: true): () {
      _openInbox();
      return true;
    },
    primaryShortcut(LogicalKeyboardKey.keyD, shift: true): () {
      if (MediaQuery.sizeOf(context).width < _narrowWidth) return false;
      _toggleSidebar();
      return true;
    },
    const SingleActivator(LogicalKeyboardKey.escape): _escapeKey,
    const SingleActivator(LogicalKeyboardKey.escape, shift: true): () {
      _markListRead();
      return true;
    },
  };

  /// Sees every key press before the focused widget does, so shortcuts
  /// work wherever focus is (or when nothing has it). Only while this
  /// screen is on top: dialogs, sheets and pages pushed over it keep their
  /// own keys.
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    var handled = false;
    for (final MapEntry(key: activator, value: action) in _bindings.entries) {
      if (activator.accepts(event, keyboard)) {
        handled = action();
        break;
      }
    }
    handled = handled || _typeToCompose(event, keyboard);
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// The text field that has focus, if any.
  static EditableTextState? get _focusedField {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null || !ctx.mounted) return null;
    return ctx.findAncestorStateOfType<EditableTextState>();
  }

  /// Ctrl/⌘+K with text selected in a field makes a link instead.
  bool _quickSwitcherKey() {
    final field = _focusedField;
    if (field != null && !field.textEditingValue.selection.isCollapsed) {
      return false;
    }
    _openQuickSwitcher();
    return true;
  }

  Future<void> _openQuickSwitcher() async {
    final picked = await showQuickSwitcher(
      context,
      client,
      currentRoomId: _roomId,
    );
    if (picked == null || !mounted) return;
    if (picked.isSpace) {
      _selectSpace(picked.id);
    } else {
      _goToRoom(picked.id);
    }
  }

  /// Escape in a text field belongs to the field: the composer cancels a
  /// reply or edit, or passes it on to [_withRoomShortcutTarget]. Anywhere else it
  /// marks the open room read.
  bool _escapeKey() {
    if (_focusedField != null || !_roomKeys.attached) return false;
    _roomKeys.escape();
    return true;
  }

  /// A letter typed while no text field has focus starts a message in the
  /// open room, like Discord.
  bool _typeToCompose(KeyEvent event, HardwareKeyboard keyboard) {
    final char = event.character;
    if (char == null || char.isEmpty || !_roomKeys.attached) return false;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return false;
    }
    final code = char.codeUnitAt(0);
    if (code < 0x20 || code == 0x7f) return false;
    if (_focusedField != null) return false;
    // Space activates a focused button; leave that alone.
    final focus = FocusManager.instance.primaryFocus;
    if (char == ' ' && focus != null && focus is! FocusScopeNode) return false;
    return _roomKeys.type(char);
  }

  /// Alt+↑/↓: the previous or next room in the list on screen. With
  /// [unreadOnly], the previous or next unread room, wrapping around and
  /// falling back to unread rooms in other spaces.
  bool _stepRoom(int direction, {bool unreadOnly = false}) {
    final space = _spaceId == null ? null : client.getRoomById(_spaceId!);
    final rooms = RoomListPanel.sortedRooms(client, space);
    final current = rooms.indexWhere((r) => r.id == _roomId);
    final n = rooms.length;
    if (!unreadOnly) {
      if (n == 0) return true;
      final next = current < 0
          ? (direction > 0 ? 0 : n - 1)
          : (current + direction).clamp(0, n - 1);
      if (rooms[next].id != _roomId) _openRoom(rooms[next]);
      return true;
    }
    for (var step = 1; step <= n; step++) {
      final i = current < 0
          ? (direction > 0 ? step - 1 : n - step)
          : (current + direction * step) % n;
      final room = rooms[i < 0 ? i + n : i];
      if (room.id != _roomId && room.isUnreadOrInvited) {
        _openRoom(room);
        return true;
      }
    }
    // Nothing unread here: try everywhere else, newest first.
    final elsewhere =
        client.rooms
            .where((r) => !r.isSpace && r.id != _roomId && r.isUnreadOrInvited)
            .toList()
          ..sort(
            (a, b) =>
                b.latestEventReceivedTime.compareTo(a.latestEventReceivedTime),
          );
    if (elsewhere.isNotEmpty) {
      _goToRoom(elsewhere.first.id);
    } else {
      _snack('No unread rooms');
    }
    return true;
  }

  /// Opens [roomId] from anywhere, switching to a space it sits in when
  /// it isn't on the list shown now (Home first, then the spaces).
  void _goToRoom(String roomId) {
    if (client.getRoomById(roomId) == null) return;
    bool listed(Room? space) =>
        RoomListPanel.roomsFor(client, space).any((r) => r.id == roomId);
    final shown = _spaceId == null ? null : client.getRoomById(_spaceId!);
    String? spaceId = _spaceId;
    if (!listed(shown)) {
      spaceId = listed(null)
          ? null
          : client.topLevelSpaces.where(listed).firstOrNull?.id ??
                client.joinedSpaces.where(listed).firstOrNull?.id;
      if (spaceId != _spaceId) _rememberSpace(spaceId);
    }
    setState(() {
      _spaceId = spaceId;
      _roomId = roomId;
      _setLastRoom(spaceId, roomId);
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// Shift+Escape: marks every unread room on the list read.
  Future<void> _markListRead() async {
    final space = _spaceId == null ? null : client.getRoomById(_spaceId!);
    final unread = RoomListPanel.roomsFor(client, space)
        .where((r) => r.membership == Membership.join)
        .where((r) => r.isUnread || r.markedUnread)
        .toList();
    if (unread.isEmpty) {
      _snack('Everything here is already read');
      return;
    }
    final where = space == null ? 'Home' : space.getLocalizedDisplayname();
    _snack(
      'Marked ${unread.length} ${unread.length == 1 ? 'room' : 'rooms'} '
      'in $where as read',
    );
    await Future.wait(
      unread.map(
        (r) => markRoomRead(client, r.id, null).catchError(
          (Object e) => debugPrint('Could not mark ${r.id} read: $e'),
        ),
      ),
    );
  }

  void _snack(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
      );
  }

  /// Escape from the composer, with no reply or edit to cancel, bubbles
  /// up to here: mark the room read.
  Widget _withRoomShortcutTarget(Widget roomView) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): _roomKeys.escape,
    },
    child: roomView,
  );

  /// The pending jump for [room], if any.
  JumpRequest? _jumpFor(Room room) => _jumpRoomId == room.id ? _jump : null;

  /// Keeps notifications quiet for the room on screen and clears its
  /// notification once it's opened.
  void _trackActiveRoom(String? roomId) {
    if (_notifications.activeRoomId == roomId) return;
    _notifications.activeRoomId = roomId;
  }

  void _selectSpace(String? spaceId) {
    _rememberSpace(spaceId);
    setState(() {
      _spaceId = spaceId;
      final last = _lastRoom[spaceId];
      final wide = MediaQuery.sizeOf(context).width >= _narrowWidth;
      // On phones, picking a space shows its room list rather than a chat.
      _roomId =
          wide &&
              last != null &&
              client.getRoomById(last)?.membership == Membership.join
          ? last
          : null;
    });
  }

  void _openRoom(Room room) {
    setState(() {
      _roomId = room.id;
      _setLastRoom(_spaceId, room.id);
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// Opens [room] with the thread at [root] on top (a thread row in the
  /// room list). Back from the thread lands in the room.
  void _openThread(Room room, Event root) {
    setState(() {
      _roomId = room.id;
      _setLastRoom(_spaceId, room.id);
      _jump = JumpRequest.thread(root);
      _jumpRoomId = room.id;
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// The user left [room] from the room list or its settings.
  void _leftRoom(Room room) {
    if (room.id == _roomId) _closeRoom();
  }

  void _closeRoom() {
    setState(() {
      _setLastRoom(_spaceId, null);
      _roomId = null;
    });
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => SettingsPage(client: client)));
  }

  void _openEncryption() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => EncryptionPage(client: client)));
  }

  Future<void> _newChat() async {
    final roomId = await showNewChatDialog(context, client);
    if (roomId == null || !mounted) return;
    final space = _spaceId == null ? null : client.getRoomById(_spaceId!);
    final inSpace =
        space != null && space.spaceChildren.any((c) => c.roomId == roomId);
    setState(() {
      if (!inSpace) _spaceId = null;
      _roomId = roomId;
      _setLastRoom(_spaceId, roomId);
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  void _toggleSidebar() =>
      SidebarPrefs.setCollapsed(!SidebarPrefs.collapsed.value);

  Widget _roomList({bool collapsed = false, bool collapsible = false}) =>
      RoomListPanel(
        collapsed: collapsed,
        onToggleCollapsed: collapsible ? _toggleSidebar : null,
        client: client,
        spaceId: _spaceId,
        selectedRoomId: _roomId,
        onOpen: _openRoom,
        onOpenThread: _openThread,
        onNewChat: _newChat,
        onOpenSettings: _openSettings,
        onSearch: _openSearch,
        onInbox: _openInbox,
        onSelectSpace: _selectSpace,
        onLeft: _leftRoom,
        banner: EncryptionBanner(client: client, onTap: _openEncryption),
      );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: client.onSync.stream,
      builder: (context, _) {
        // A space or room we were showing may have been left elsewhere.
        if (_spaceId != null && client.getRoomById(_spaceId!) == null) {
          _spaceId = null;
        }
        final room = _roomId == null ? null : client.getRoomById(_roomId!);
        // A jump only applies while its room stays open.
        if (_jumpRoomId != null && _jumpRoomId != room?.id) {
          _jump = null;
          _jumpRoomId = null;
        }
        _trackActiveRoom(room?.id);
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            if (width < _narrowWidth) return _buildNarrow(room, width);
            return _buildWide(room, width >= _wideWidth, width);
          },
        );
      },
    );
  }

  Widget _buildWide(Room? room, bool inlineMembers, double windowWidth) {
    final c = DampColors.of(context);
    // Narrower windows open search and the inbox as full pages instead.
    final searchShown = _searchOpen && inlineMembers;
    final inboxShown = _inboxOpen && inlineMembers && !searchShown;
    return Scaffold(
      key: _scaffoldKey,
      // Members open from the room header's overflow menu, not a swipe.
      endDrawerEnableOpenDragGesture: false,
      endDrawer: room != null && !inlineMembers
          ? Drawer(
              width: 240,
              child: MemberPanel(room: room, onOpenRoom: _openRoomById),
            )
          : null,
      body: Row(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([
              SidebarPrefs.width,
              SidebarPrefs.collapsed,
            ]),
            builder: (context, _) {
              final collapsed = SidebarPrefs.collapsed.value;
              final maxWidth = SidebarPrefs.maxFor(
                windowWidth,
                reserved: searchShown
                    ? searchPanelWidth + 1
                    : inboxShown
                    ? inboxPanelWidth + 1
                    : 0,
              );
              final width = collapsed
                  ? SidebarPrefs.railWidth
                  : SidebarPrefs.width.value.clamp(
                      SidebarPrefs.minWidth,
                      maxWidth,
                    );
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: width,
                    child: _roomList(collapsed: collapsed, collapsible: true),
                  ),
                  SidebarResizeHandle(width: width, maxWidth: maxWidth),
                ],
              );
            },
          ),
          Expanded(
            child: room == null
                ? const _NoRoomSelected()
                : _withRoomShortcutTarget(
                    RoomView(
                      key: ValueKey(room.id),
                      room: room,
                      keys: _roomKeys,
                      onLeft: _closeRoom,
                      onOpenRoom: _openRoomById,
                      onSearch: () => _openSearch(room: room),
                      jumpTo: _jumpFor(room),
                      membersShown:
                          inlineMembers &&
                          _membersOpen &&
                          !searchShown &&
                          !inboxShown,
                      onToggleMembers: inlineMembers
                          ? () => setState(() {
                              _membersOpen =
                                  searchShown || inboxShown || !_membersOpen;
                              if (_membersOpen) {
                                _searchOpen = false;
                                _inboxOpen = false;
                              }
                            })
                          : () => _scaffoldKey.currentState?.openEndDrawer(),
                    ),
                  ),
          ),
          if (searchShown) ...[
            VerticalDivider(width: 1, color: c.divider),
            _searchPanel(),
          ] else if (inboxShown) ...[
            VerticalDivider(width: 1, color: c.divider),
            SizedBox(
              width: inboxPanelWidth,
              child: InboxPage(
                client: client,
                onOpen: _openInboxItem,
                onClose: () => setState(() => _inboxOpen = false),
              ),
            ),
          ] else if (room != null && inlineMembers && _membersOpen) ...[
            VerticalDivider(width: 1, color: c.divider),
            MemberPanel(room: room, onOpenRoom: _openRoomById),
          ],
        ],
      ),
    );
  }

  Widget _buildNarrow(Room? room, double width) {
    if (room == null) {
      return Scaffold(key: _scaffoldKey, body: _roomList());
    }
    // Back (Android button or gesture) returns to the room list.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        final scaffold = _scaffoldKey.currentState;
        if (scaffold != null &&
            (scaffold.isDrawerOpen || scaffold.isEndDrawerOpen)) {
          scaffold.closeDrawer();
          scaffold.closeEndDrawer();
          return;
        }
        setState(() => _roomId = null);
      },
      child: Scaffold(
        key: _scaffoldKey,
        endDrawerEnableOpenDragGesture: false,
        endDrawer: Drawer(
          width: 260,
          child: MemberPanel(room: room, onOpenRoom: _openRoomById),
        ),
        body: _withRoomShortcutTarget(
          RoomView(
            key: ValueKey(room.id),
            room: room,
            keys: _roomKeys,
            onLeft: _closeRoom,
            onOpenRoom: _openRoomById,
            onSearch: () => _openSearch(room: room),
            jumpTo: _jumpFor(room),
            leading: IconButton(
              tooltip: 'Back to rooms',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _roomId = null),
            ),
            onToggleMembers: () => _scaffoldKey.currentState?.openEndDrawer(),
          ),
        ),
      ),
    );
  }
}

class _NoRoomSelected extends StatelessWidget {
  const _NoRoomSelected();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ColoredBox(
      color: c.chat,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.water_drop_outlined, size: 72, color: c.selected),
            const SizedBox(height: 16),
            Text(
              'Pick a room to start chatting',
              style: TextStyle(color: c.muted, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}
