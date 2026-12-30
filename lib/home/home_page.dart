import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../calls/call_dock.dart';
import '../calls/room_call.dart';
import '../encryption/encryption_banner.dart';
import '../encryption/encryption_page.dart';
import '../lists/room_lists.dart';
import '../messages/auto_resend.dart';
import '../inbox/inbox.dart';
import '../inbox/inbox_page.dart';
import '../inbox/saved_messages.dart';
import '../notifications/notification_actions.dart';
import '../notifications/notification_service.dart';
import '../pages/room_page.dart';
import '../rooms/room_settings_page.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../share/share_receiver.dart';
import '../share/share_target_page.dart';
import '../shortcuts/quick_switcher.dart';
import '../shortcuts/shortcut_bindings.dart';
import '../shortcuts/shortcuts_help.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/new_chat_dialog.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/motion.dart';
import '../widgets/fold.dart';
import '../widgets/side_panel.dart';
import 'member_panel.dart';
import '../settings/appearance_settings.dart';
import 'room_list_filter.dart';
import 'room_list_panel.dart';
import 'sidebar_prefs.dart';
import 'sidebar_resize_handle.dart';
import 'invites.dart';
import 'layout_prefs.dart';
import 'spaces.dart';
import 'startup_prefs.dart';

/// Below this width the rail and room list move into a drawer.
const _narrowWidth = 700.0;

/// Width of room or space settings beside the chat.
const settingsPanelWidth = 420.0;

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
  final _narrowListKey = GlobalKey();
  final _narrowSwipeKey = GlobalKey<EdgeSwipeBackState>();

  /// Null = Home.
  String? _spaceId;
  String? _roomId;

  /// Last room opened in each space (null key = Home), so switching back
  /// lands where the user left off.
  final _lastRoom = <String?, String>{};

  /// A message to scroll to once its room is open (a search result).
  JumpRequest? _jump;
  String? _jumpRoomId;

  /// The last search from the room list, shown again next time.
  String _lastQuery = '';

  /// What shows right of the chat on wide layouts: the member list,
  /// search, the inbox, or a room's media, pins, threads or a thread. The
  /// top entry shows; a thread opened from another panel stacks on it so
  /// Back returns there (kept alive underneath).
  final List<_Panel> _panels = [];
  String _searchSeed = '';
  final _searchKey = GlobalKey<SearchPageState>();

  /// A room panel to reopen in the next room (media, pins or threads
  /// follow the user from room to room).
  (RoomPanelKind, String?)? _reopenPanel;

  _Panel? get _topPanel => _panels.lastOrNull;
  bool _showing(_PanelKind kind) => _topPanel?.kind == kind;

  bool get _membersOpen => _showing(_PanelKind.members);

  /// The open room's actions for keyboard shortcuts.
  final _roomKeys = RoomShortcutTarget();

  Client get client => widget.client;

  NotificationService get _notifications => NotificationService.instance;
  StreamSubscription<NotificationPayload>? _openRoomSub;

  @override
  void initState() {
    super.initState();
    RoomCall.active.addListener(_onCallDockChanged);
    CallDock.docked.addListener(_onCallDockChanged);
    // Tapping a notification opens its room.
    _openRoomSub = _notifications.openRoomRequests.listen(_openNotification);
    _restoreLastSpace();
    SidebarPrefs.load();
    LayoutPrefs.load();
    LayoutPrefs.panelsMinWidth.addListener(_onLayoutChanged);
    // Starts collecting mentions and replies for the inbox badge.
    Inbox.of(client);
    // Sends messages that were cut off (app closed, connection lost).
    AutoResend.of(client);
    // Keeps shared lists current and sends changes made offline.
    ListsHub.of(client);
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = _notifications.takePendingOpen();
      if (pending != null) _openNotification(pending);
      _onShared();
    });
    // Files and links shared from other apps: ask which chat they go to.
    ShareReceiver.instance.incoming.addListener(_onShared);
  }

  bool _sharing = false;

  /// Something was shared to dampchat from another app: pick a chat, then
  /// open it with the files and text waiting in its composer.
  Future<void> _onShared() async {
    if (_sharing || !mounted) return;
    if (ShareReceiver.instance.incoming.value == null) return;
    _sharing = true;
    try {
      final content = ShareReceiver.instance.takeIncoming()!;
      final picked = await showShareTarget(context, client, content);
      if (picked == null || !mounted) return;
      final (room, shared) = picked;
      ShareDelivery.deliver(room.id, shared);
      _openRoomById(room.id);
    } finally {
      _sharing = false;
      // Another share came in while picking.
      if (mounted && ShareReceiver.instance.incoming.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onShared());
      }
    }
  }

  void _onCallDockChanged() {
    if (mounted) setState(() {});
  }

  void _onLayoutChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    RoomCall.active.removeListener(_onCallDockChanged);
    CallDock.docked.removeListener(_onCallDockChanged);
    LayoutPrefs.panelsMinWidth.removeListener(_onLayoutChanged);
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _openRoomSub?.cancel();
    ShareReceiver.instance.incoming.removeListener(_onShared);
    _notifications.activeRoomId = null;
    super.dispose();
  }

  String get _lastSpaceKey => 'home.lastSpace.${client.userID}';
  String get _lastRoomsKey => 'home.lastRooms.${client.userID}';

  /// The room on screen when the app last closed (any layout), so phones
  /// reopen it too. Missing when the room list was showing.
  String get _openRoomKey => 'home.openRoom.${client.userID}';

  /// Set once the launch restore is done; until then the open room isn't
  /// saved, so the empty first frames don't wipe the one to restore.
  bool _restoreDone = false;
  String? _savedOpenRoom;

  Future<void> _restoreLastSpace() async {
    try {
      await _restore();
    } finally {
      _restoreDone = true;
      if (mounted) _saveOpenRoom(_roomId);
    }
  }

  /// Opens what Settings › Startup asks for: by default the space and
  /// room open when the app last closed (wide layouts fall back to the
  /// space's last room); or a fixed space. A notification tap or anything
  /// the user opens first wins.
  Future<void> _restore() async {
    final store = SharedPreferencesAsync();
    String? spaceId;
    String? openRoom;
    final choice = await StartupPrefs.load(client);
    try {
      spaceId = await store.getString(_lastSpaceKey);
      openRoom = _savedOpenRoom = await store.getString(_openRoomKey);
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
    if (choice is StartInSpace) {
      spaceId = choice.spaceId;
      openRoom = null;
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

    // Phones only reopen a room that was on screen; wide layouts also
    // show the space's last room, as switching spaces does.
    final roomId = openRoom ?? (_listBesideChat ? _lastRoom[spaceId] : null);
    if (roomId == null) return;
    bool joined() => client.getRoomById(roomId)?.membership == Membership.join;
    if (!joined()) {
      try {
        await client.onSync.stream
            .firstWhere((_) => joined())
            .timeout(const Duration(seconds: 15));
      } catch (_) {
        // Left or gone: forget it and keep showing the list.
        if (_lastRoom[spaceId] == roomId) _setLastRoom(spaceId, null);
        return;
      }
    }
    // Only if the user hasn't picked something meanwhile.
    if (!mounted || _spaceId != spaceId || _roomId != null) return;
    setState(() {
      _roomId = roomId;
      _setLastRoom(spaceId, roomId);
    });
  }

  /// Saves the room on screen for the next launch.
  void _saveOpenRoom(String? roomId) {
    if (!_restoreDone || roomId == _savedOpenRoom) return;
    _savedOpenRoom = roomId;
    final store = SharedPreferencesAsync();
    (roomId == null
            ? store.remove(_openRoomKey)
            : store.setString(_openRoomKey, roomId))
        .catchError((Object e) => debugPrint('Could not save open room: $e'));
  }

  /// The room list shows beside the chat: a wide window, or a foldable
  /// opened up (list on one half, chat on the other).
  bool get _listBesideChat =>
      MediaQuery.sizeOf(context).width >= _narrowWidth ||
      VerticalFold.of(context) != null;

  /// Panels (members, search, inbox, threads, settings) open inside the
  /// home layout rather than as full pages: beside the chat on very wide
  /// windows, or in place of the room list across a fold.
  bool get _panelsInline =>
      LayoutPrefs.panelsBesideChat(MediaQuery.sizeOf(context).width) ||
      VerticalFold.of(context) != null;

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
    if (_panelsInline) {
      final panel = _searchKey.currentState;
      if (_showing(_PanelKind.search) && panel != null) {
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
        _panels
          ..clear()
          ..add(const _Panel(_PanelKind.search));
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
    _closePanels();
  }

  /// Closes everything right of the chat.
  void _closePanels() {
    if (_panels.isEmpty) return;
    setState(_panels.clear);
  }

  /// Back from a stacked panel (a thread) to the one underneath.
  void _popPanel() {
    if (_panels.isEmpty) return;
    setState(_panels.removeLast);
  }

  /// Opens [kind] as the only panel, or closes it if it's already on top.
  void _togglePanel(_PanelKind kind) {
    setState(() {
      final open = _showing(kind);
      _panels.clear();
      if (!open) _panels.add(_Panel(kind));
    });
  }

  /// A room asked to show media, pins, threads or a thread beside it.
  /// Media, pins and threads toggle; a thread stacks on whatever is open
  /// (replacing another thread) so Back returns to the list or search.
  void _showRoomPanel(RoomPanel panel) {
    final next = _Panel(_PanelKind.room, panel);
    setState(() {
      _reopenPanel = null;
      final top = _topPanel?.room;
      if (panel.kind != RoomPanelKind.thread) {
        final open = top?.kind == panel.kind && top?.roomId == panel.roomId;
        _panels.clear();
        if (!open) _panels.add(next);
        return;
      }
      if (top?.kind == RoomPanelKind.thread) {
        if (top!.threadRootId == panel.threadRootId &&
            top.roomId == panel.roomId) {
          return;
        }
        _panels.removeLast();
      }
      _panels.add(next);
    });
  }

  /// Opens [room]'s settings (a room or a space): beside the chat on wide
  /// layouts (again to close them), full screen otherwise.
  void _openRoomSettings(Room room) {
    if (_panelsInline) {
      setState(() {
        final open =
            _showing(_PanelKind.settings) &&
            _topPanel!.settingsRoomId == room.id;
        _panels.clear();
        _reopenPanel = null;
        if (!open) _panels.add(_Panel.settings(room.id));
      });
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoomSettingsPage(
          room: room,
          onLeft: () => _leftSettingsRoom(room),
          onOpenRoom: _openRoomById,
        ),
      ),
    );
  }

  /// After leaving [room] from its settings: a room closes, a space shown
  /// on the list goes back to Home.
  void _leftSettingsRoom(Room room) {
    if (room.isSpace) {
      if (_spaceId == room.id) _selectSpace(null);
    } else {
      _leftRoom(room);
    }
  }

  Widget _settingsPanel(_Panel panel) {
    final room = client.getRoomById(panel.settingsRoomId!);
    if (room == null) return const SizedBox.shrink();
    return SidePanelNavigator(
      page: (_) => RoomSettingsPage(
        room: room,
        onLeft: () => _leftSettingsRoom(room),
        onOpenRoom: _openRoomById,
      ),
    );
  }

  /// The room open when panels were last laid out, so room settings can
  /// follow the user to the next room.
  String? _panelRoomId;

  /// Drops panels that belong to another room than [roomId]. If the room
  /// changed under media, pins, threads or its settings, the new room
  /// opens its own.
  void _dropPanelsOfOtherRooms(String? roomId) {
    final previous = _panelRoomId;
    _panelRoomId = roomId;
    if (previous != roomId) {
      final i = _panels.indexWhere(
        (p) => p.kind == _PanelKind.settings && p.settingsRoomId == previous,
      );
      if (i != -1) {
        if (roomId == null) {
          _panels.removeAt(i);
        } else {
          _panels[i] = _Panel.settings(roomId);
        }
      }
    }
    // Settings of a room or space that was left elsewhere.
    _panels.removeWhere(
      (p) =>
          p.kind == _PanelKind.settings &&
          (client.getRoomById(p.settingsRoomId!)?.membership ??
                  Membership.leave) ==
              Membership.leave,
    );
    final first = _panels.firstOrNull?.room;
    if (first != null &&
        first.roomId != roomId &&
        first.kind != RoomPanelKind.thread) {
      _reopenPanel = (first.kind, roomId);
    }
    _panels.removeWhere((p) => p.room != null && p.room!.roomId != roomId);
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
    if (_panelsInline) {
      _togglePanel(_PanelKind.inbox);
      return;
    }
    final target = await openInbox(context, client);
    if (target != null && mounted) _openInboxTarget(target);
  }

  /// Opens the inbox on [tab]. Pressed again while that list shows, it
  /// closes the panel.
  void _openInboxTab(InboxTab tab) {
    final showing = _panelsInline && _showing(_PanelKind.inbox);
    if (showing && InboxPage.tab.value != tab) {
      InboxPage.tab.value = tab;
      return;
    }
    InboxPage.tab.value = tab;
    _openInbox();
  }

  /// Opens an inbox or saved message: its thread, or its room scrolled to
  /// it.
  Future<void> _openInboxTarget(InboxTarget target) async {
    final rootId = target.threadRootId;
    final room = client.getRoomById(target.roomId);
    if (rootId == null || room == null) {
      _openRoomById(target.roomId, eventId: target.eventId);
      return;
    }
    Event? root;
    try {
      root = await room.getEventById(rootId);
    } catch (e) {
      debugPrint('Could not load thread root $rootId: $e');
    }
    if (!mounted) return;
    _openRoomById(
      target.roomId,
      jump: root == null
          ? JumpRequest(target.eventId)
          : JumpRequest.thread(root),
    );
  }

  /// A tapped notification: its thread when the newest message it showed
  /// is a thread reply, otherwise its room.
  Future<void> _openNotification(NotificationPayload payload) async {
    _notifications.pendingOpen = null;
    var room = client.getRoomById(payload.roomId);
    if (room == null) {
      // Started by the tap: a room joined since the last sync isn't loaded
      // yet. Wait for it rather than dropping the tap.
      try {
        await client.onSync.stream
            .firstWhere((_) => client.getRoomById(payload.roomId) != null)
            .timeout(const Duration(seconds: 30));
      } catch (_) {
        debugPrint('Notification room ${payload.roomId} never appeared');
        return;
      }
      if (!mounted) return;
      room = client.getRoomById(payload.roomId)!;
    }
    final rootId = payload.threadRootId;
    if (rootId == null) {
      _openRoomById(payload.roomId);
      return;
    }
    Event? root;
    try {
      root = await room.getEventById(rootId);
    } catch (e) {
      debugPrint('Could not load thread root $rootId: $e');
    }
    if (!mounted) return;
    _openRoomById(
      room.id,
      jump: root == null ? null : JumpRequest.thread(root),
    );
  }

  void _openRoomById(String roomId, {String? eventId, JumpRequest? jump}) {
    _notifications.pendingOpen = null;
    final room = client.getRoomById(roomId);
    if (room == null || !mounted) return;
    // Pop settings or a viewer that might be on top.
    Navigator.of(context).popUntil((route) => route.isFirst);
    // Show the room inside a space that lists it, not on Home where it
    // isn't listed (Back would land on the wrong list).
    final spaceId = _spaceFor(roomId);
    if (spaceId != _spaceId) _rememberSpace(spaceId);
    setState(() {
      _spaceId = spaceId;
      _roomId = roomId;
      _setLastRoom(spaceId, roomId);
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

  /// App-wide shortcuts, by action; the keys come from [ShortcutBindings].
  /// Each returns false to let the key through.
  late final Map<ShortcutAction, bool Function()> _bindings = {
    ShortcutAction.quickSwitcher: _quickSwitcherKey,
    ShortcutAction.help: () {
      _showShortcutsHelp();
      return true;
    },
    ShortcutAction.settings: () {
      _openSettings();
      return true;
    },
    ShortcutAction.searchRoom: () {
      final room = _roomId == null ? null : client.getRoomById(_roomId!);
      _openSearch(room: room);
      return true;
    },
    ShortcutAction.searchAll: () {
      _openSearch();
      return true;
    },
    ShortcutAction.previousRoom: () => _stepRoom(-1),
    ShortcutAction.nextRoom: () => _stepRoom(1),
    ShortcutAction.previousUnread: () => _stepRoom(-1, unreadOnly: true),
    ShortcutAction.nextUnread: () => _stepRoom(1, unreadOnly: true),
    ShortcutAction.inbox: () {
      _openInboxTab(InboxTab.activity);
      return true;
    },
    ShortcutAction.savedMessages: () {
      _openInboxTab(InboxTab.saved);
      return true;
    },
    ShortcutAction.saveMessage: () {
      final event = hoveredMessage.value;
      if (event == null || !canSaveForLater(event)) return false;
      toggleSavedForLater(context, event);
      return true;
    },
    ShortcutAction.toggleSidebar: () {
      if (!_listBesideChat || VerticalFold.of(context) != null) return false;
      _toggleSidebar();
      return true;
    },
    ShortcutAction.markRead: _escapeKey,
    ShortcutAction.markAllRead: () {
      _markListRead();
      return true;
    },
  };

  void _showShortcutsHelp() => showShortcutsHelp(
    context,
    onCustomize: () => _openSettings(section: 'shortcuts'),
  );

  /// Sees every key press before the focused widget does, so shortcuts
  /// work wherever focus is (or when nothing has it). Only while this
  /// screen is on top: dialogs, sheets and pages pushed over it keep their
  /// own keys.
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    if (ShortcutBindings.recording > 0) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final shortcuts = ShortcutBindings.instance;
    var handled = false;
    for (final MapEntry(key: action, value: run) in _bindings.entries) {
      if (shortcuts.matches(action, event, keyboard)) {
        handled = run();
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

  /// The quick switcher key with text selected in a field makes a link
  /// instead (when both share a key, as by default).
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

  /// Mark read (Esc by default) in a text field belongs to the field: the
  /// composer cancels a reply or edit, or passes it on to
  /// [_withRoomShortcutTarget]. Anywhere else it marks the open room read.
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
    final spaceId = _spaceFor(roomId);
    if (spaceId != _spaceId) _rememberSpace(spaceId);
    setState(() {
      _spaceId = spaceId;
      _roomId = roomId;
      _setLastRoom(spaceId, roomId);
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// The space whose list [roomId] should show in: the one on screen
  /// if it lists the room, else Home if it does, else the space the room
  /// was last opened in, a top-level space, or any space that has it.
  String? _spaceFor(String roomId) {
    bool listed(Room? space) =>
        RoomListPanel.roomsFor(client, space).any((r) => r.id == roomId);
    if (AppearancePrefs.allChats.value) {
      // One list for everything: widen the filter if it hides the room.
      if (!listed(null)) RoomListFilters.set(RoomListFilter.all);
      return _spaceId;
    }
    final shown = _spaceId == null ? null : client.getRoomById(_spaceId!);
    if (listed(shown)) return _spaceId;
    if (listed(null)) return null;
    final spaces = client.joinedSpaces.where(listed).toList();
    if (spaces.isEmpty) return null;
    return spaces.where((s) => _lastRoom[s.id] == roomId).firstOrNull?.id ??
        client.topLevelSpaces.where(listed).firstOrNull?.id ??
        spaces.first.id;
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
    final where = AppearancePrefs.allChats.value
        ? RoomListFilters.filter.value.label(client)
        : space == null
        ? 'Home'
        : space.getLocalizedDisplayname();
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
    bindings: {const BoundShortcut(ShortcutAction.markRead): _roomKeys.escape},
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
      final wide = _listBesideChat;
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

  void _openSettings({String? section}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => section == null
            ? SettingsPage(client: client)
            : SettingsPage(client: client, initialSection: section),
      ),
    );
  }

  void _openEncryption() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => EncryptionPage(client: client)));
  }

  Future<void> _newChat() async {
    final roomId = await showNewChatDialog(context, client);
    if (roomId == null || !mounted) return;
    final spaceId = _spaceFor(roomId);
    if (spaceId != _spaceId) _rememberSpace(spaceId);
    setState(() {
      _spaceId = spaceId;
      _roomId = roomId;
      _setLastRoom(spaceId, roomId);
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
        onOpenRoomSettings: _openRoomSettings,
        banner: EncryptionBanner(client: client, onTap: _openEncryption),
      );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: client.onSync.stream,
      builder: (context, _) {
        // Invites restored from the cache need their full state for the
        // inviter's name and message.
        loadInviteStates(client, () {
          if (mounted) setState(() {});
        });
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
        _saveOpenRoom(room?.id);
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final fold = VerticalFold.of(context);
            if (fold != null) return _buildWide(room, true, width, fold: fold);
            // A hinge the other way (top and bottom screens): one screen.
            return OnePane(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  if (width < _narrowWidth) return _buildNarrow(room, width);
                  return _buildWide(
                    room,
                    LayoutPrefs.panelsBesideChat(width),
                    width,
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  /// Width of [panel] beside the chat.
  static double _panelWidth(_Panel panel) => switch (panel.kind) {
    _PanelKind.members => memberPanelWidth,
    _PanelKind.search => searchPanelWidth,
    _PanelKind.inbox => inboxPanelWidth,
    _PanelKind.room => roomPanelWidth,
    _PanelKind.settings => settingsPanelWidth,
  };

  Widget _panelBody(_Panel panel, Room? room) => switch (panel.kind) {
    _PanelKind.members => MemberPanel(
      room: room!,
      onOpenRoom: _openRoomById,
      onClose: _closePanels,
    ),
    _PanelKind.search => _searchPanel(),
    _PanelKind.inbox => InboxPage(
      client: client,
      onOpen: _openInboxTarget,
      onClose: _closePanels,
    ),
    _PanelKind.room => panel.room!.child,
    _PanelKind.settings => _settingsPanel(panel),
  };

  /// The panels right of the chat: the top one shows, the rest stay alive
  /// underneath so Back returns to them as they were.
  Widget _rightPanels(List<_Panel> panels, Room? room) {
    final c = DampColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        VerticalDivider(width: 1, color: c.divider),
        SizedBox(
          width: _panelWidth(panels.last),
          // Each page a panel shows fades in rather than popping in.
          child: FadeOnChange(
            trigger: panels.last.id,
            child: _panelStack(panels, room),
          ),
        ),
      ],
    );
  }

  /// [panels] with the top one showing.
  Widget _panelStack(List<_Panel> panels, Room? room) => IndexedStack(
    index: panels.length - 1,
    sizing: StackFit.expand,
    children: [
      for (var i = 0; i < panels.length; i++)
        SidePanelScope(
          key: ValueKey(panels[i].id),
          onClose: panels[i].kind == _PanelKind.search
              ? _closeSearch
              : _closePanels,
          onBack: i == 0 ? null : _popPanel,
          child: SidePanelEscape(child: _panelBody(panels[i], room)),
        ),
    ],
  );

  /// The left half of a foldable opened up: the room list, or the open
  /// panel in its place (the chat keeps the right half). The fold or hinge
  /// itself stays empty.
  Widget _foldPane(VerticalFold fold, List<_Panel> panels, Room? room) {
    final c = DampColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: fold.left,
          child: panels.isEmpty ? _roomList() : _panelStack(panels, room),
        ),
        if (fold.width >= 1)
          SizedBox(
            width: fold.width,
            child: ColoredBox(color: c.sidebar),
          )
        else
          // A fold in one screen: a hairline on it, the chat right after.
          SizedBox(
            width: 0,
            child: OverflowBox(
              maxWidth: 1,
              child: VerticalDivider(width: 1, color: c.divider),
            ),
          ),
      ],
    );
  }

  Widget _buildWide(
    Room? room,
    bool inlineMembers,
    double windowWidth, {
    VerticalFold? fold,
  }) {
    // Narrower windows open these as full pages (members in a drawer).
    _dropPanelsOfOtherRooms(room?.id);
    final panels = inlineMembers
        ? _panels
              .where((p) => p.kind != _PanelKind.members || room != null)
              .toList()
        : const <_Panel>[];
    final top = panels.lastOrNull;
    // A call docked beside the chat (its own column, right of any panel).
    final dockCall = inlineMembers && fold == null && CallDock.docked.value
        ? RoomCall.active.value
        : null;
    final reserved =
        (top == null || fold != null ? 0.0 : _panelWidth(top) + 1) +
        (dockCall == null ? 0.0 : CallDock.width + 1);
    final reopen = _reopenPanel;
    // Across a fold, Back closes a panel to show the room list again.
    return PopScope(
      canPop: fold == null || panels.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _popPanel();
      },
      child: Scaffold(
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
            if (fold != null)
              _foldPane(fold, panels, room)
            else
              ListenableBuilder(
                listenable: Listenable.merge([
                  SidebarPrefs.width,
                  SidebarPrefs.collapsed,
                ]),
                builder: (context, _) {
                  // A panel in a window too narrow for the full list as
                  // well: the list shows as its rail until the panel
                  // closes, so the chat keeps a readable width.
                  final squeezed =
                      reserved > 0 &&
                      windowWidth - SidebarPrefs.minWidth - 1 - reserved <
                          LayoutPrefs.minChatBesidePanel;
                  if (squeezed && !SidebarPrefs.collapsed.value) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: SidebarPrefs.railWidth,
                          child: _roomList(collapsed: true),
                        ),
                        VerticalDivider(
                          width: 1,
                          color: DampColors.of(context).divider,
                        ),
                      ],
                    );
                  }
                  final collapsed = SidebarPrefs.collapsed.value;
                  final maxWidth = SidebarPrefs.maxFor(
                    windowWidth,
                    reserved: reserved,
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
                        child: _roomList(
                          collapsed: collapsed,
                          collapsible: true,
                        ),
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
                        onShowPanel: inlineMembers ? _showRoomPanel : null,
                        onOpenSettings: inlineMembers
                            ? () => _openRoomSettings(room)
                            : null,
                        openPanel: top?.room?.roomId == room.id
                            ? top!.room!.kind
                            : null,
                        initialPanel: inlineMembers && reopen?.$2 == room.id
                            ? reopen!.$1
                            : null,
                        membersShown: inlineMembers && _membersOpen,
                        onToggleMembers: inlineMembers
                            ? () => _togglePanel(_PanelKind.members)
                            : () => _scaffoldKey.currentState?.openEndDrawer(),
                      ),
                    ),
            ),
            if (fold == null && panels.isNotEmpty) _rightPanels(panels, room),
            if (dockCall != null) ...[
              VerticalDivider(width: 1, color: DampColors.of(context).divider),
              SizedBox(
                width: CallDock.width,
                child: CallDock(
                  key: ValueKey(dockCall),
                  session: dockCall,
                  onOpenRoom: () => _openRoomById(dockCall.room.id),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The phone room list, kept under one key so it moves (state and
  /// all) between its own screen and the view behind a sliding room.
  Widget _narrowRoomList() => KeyedSubtree(
    key: _narrowListKey,
    child: Scaffold(body: _roomList()),
  );

  /// Back from a room to the room list on a phone: the room slides away
  /// first (see [EdgeSwipeBack]).
  void _leaveNarrowRoom() {
    final swipe = _narrowSwipeKey.currentState;
    if (swipe != null) {
      swipe.leave();
    } else {
      setState(() => _roomId = null);
    }
  }

  Widget _buildNarrow(Room? room, double width) {
    if (room == null) return _narrowRoomList();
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
        _leaveNarrowRoom();
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: EdgeSwipeBackPrefs.enabled,
        builder: (context, edgeSwipe, child) => EdgeSwipeBack(
          key: _narrowSwipeKey,
          // iPhone has no system back gesture: swiping in from either
          // screen edge returns to the room list, like Android's.
          enabled: EdgeSwipeBackPrefs.supported && edgeSwipe,
          // Opening a room slides it in over the list; Back slides it out.
          animateIn: true,
          behind: _narrowRoomList(),
          canStart: () {
            final scaffold = _scaffoldKey.currentState;
            return scaffold == null ||
                !(scaffold.isDrawerOpen || scaffold.isEndDrawerOpen);
          },
          onBack: () => setState(() => _roomId = null),
          child: child!,
        ),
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
                onPressed: _leaveNarrowRoom,
              ),
              onToggleMembers: () => _scaffoldKey.currentState?.openEndDrawer(),
            ),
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

enum _PanelKind { members, search, inbox, room, settings }

/// One panel right of the chat.
class _Panel {
  final _PanelKind kind;

  /// Set for [_PanelKind.room].
  final RoomPanel? room;

  /// The room or space whose settings show, for [_PanelKind.settings].
  final String? settingsRoomId;

  const _Panel(this.kind, [this.room]) : settingsRoomId = null;

  const _Panel.settings(String roomId)
    : kind = _PanelKind.settings,
      room = null,
      settingsRoomId = roomId;

  /// Keeps each panel's state while others stack on top of it.
  String get id => switch (room) {
    null when settingsRoomId != null => 'settings:$settingsRoomId',
    null => kind.name,
    final r => '${r.kind.name}:${r.roomId}:${r.threadRootId ?? ''}',
  };
}
