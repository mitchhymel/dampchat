import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../encryption/encryption_banner.dart';
import '../encryption/encryption_page.dart';
import '../notifications/notification_service.dart';
import '../pages/room_page.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/new_chat_dialog.dart';
import 'member_panel.dart';
import 'room_list_panel.dart';

/// Below this width the rail and room list move into a drawer.
const _narrowWidth = 700.0;

/// From this width the member list sits inline instead of in a drawer.
const _wideWidth = 1100.0;

/// Width of the room list beside the chat on wide screens.
const _listWidth = 340.0;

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

  Client get client => widget.client;

  NotificationService get _notifications => NotificationService.instance;
  StreamSubscription<String>? _openRoomSub;

  @override
  void initState() {
    super.initState();
    // Tapping a notification opens its room.
    _openRoomSub = _notifications.openRoomRequests.listen(_openRoomById);
    _restoreLastSpace();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = _notifications.takePendingRoom();
      if (pending != null) _openRoomById(pending);
    });
  }

  @override
  void dispose() {
    _openRoomSub?.cancel();
    _notifications.activeRoomId = null;
    super.dispose();
  }

  String get _lastSpaceKey => 'home.lastSpace.${client.userID}';

  /// Opens the space the user had selected last time.
  Future<void> _restoreLastSpace() async {
    try {
      final id = await SharedPreferencesAsync().getString(_lastSpaceKey);
      if (id == null || !mounted || _spaceId != null || _roomId != null) {
        return;
      }
      // The first sync may not be in yet; wait for the space to show up.
      if (client.getRoomById(id) == null) {
        await client.onSync.stream
            .firstWhere((_) => client.getRoomById(id) != null)
            .timeout(const Duration(seconds: 30));
      }
      if (!mounted || _spaceId != null || _roomId != null) return;
      setState(() => _spaceId = id);
    } catch (_) {
      // No saved space, or it never appeared: stay on Home.
    }
  }

  void _rememberSpace(String? spaceId) {
    final store = SharedPreferencesAsync();
    (spaceId == null
            ? store.remove(_lastSpaceKey)
            : store.setString(_lastSpaceKey, spaceId))
        .catchError((Object e) => debugPrint('Could not save space: $e'));
  }

  /// Opens search; from a room, limited to that room. Tapping a result
  /// opens its room at that message.
  Future<void> _openSearch({Room? room}) async {
    final target = await openSearch(
      context,
      client,
      initialQuery: room == null ? _lastQuery : roomSearchQuery(client, room),
    );
    if (target == null || !mounted) return;
    if (room == null) _lastQuery = target.query;
    _openRoomById(target.roomId, eventId: target.eventId);
  }

  void _openRoomById(String roomId, {String? eventId}) {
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
      _lastRoom[_spaceId] = roomId;
      if (eventId != null) {
        _jump = JumpRequest(eventId);
        _jumpRoomId = roomId;
      }
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// The pending jump for [room], if any.
  JumpRequest? _jumpFor(Room room) => _jumpRoomId == room.id ? _jump : null;

  /// Keeps notifications quiet for the room on screen and clears its
  /// notification once it's opened.
  void _trackActiveRoom(String? roomId) {
    if (_notifications.activeRoomId == roomId) return;
    _notifications.activeRoomId = roomId;
    if (roomId != null) _notifications.notifier.clearRoom(roomId);
  }

  void _selectSpace(String? spaceId) {
    _rememberSpace(spaceId);
    setState(() {
      _spaceId = spaceId;
      final last = _lastRoom[spaceId];
      final wide = MediaQuery.sizeOf(context).width >= _narrowWidth;
      // On phones, picking a space shows its room list rather than a chat.
      _roomId = wide && last != null && client.getRoomById(last) != null
          ? last
          : null;
    });
  }

  void _openRoom(Room room) {
    setState(() {
      _roomId = room.id;
      _lastRoom[_spaceId] = room.id;
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// The user left [room] from the room list or its settings.
  void _leftRoom(Room room) {
    if (room.id == _roomId) _closeRoom();
  }

  void _closeRoom() {
    setState(() {
      _lastRoom.remove(_spaceId);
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
      _lastRoom[_spaceId] = roomId;
    });
    _scaffoldKey.currentState?.closeDrawer();
  }

  Widget _roomList() => RoomListPanel(
    client: client,
    spaceId: _spaceId,
    selectedRoomId: _roomId,
    onOpen: _openRoom,
    onNewChat: _newChat,
    onOpenSettings: _openSettings,
    onSearch: _openSearch,
    onSelectSpace: _selectSpace,
    onLeft: _leftRoom,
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
            return _buildWide(room, width >= _wideWidth);
          },
        );
      },
    );
  }

  Widget _buildWide(Room? room, bool inlineMembers) {
    final c = DampColors.of(context);
    return Scaffold(
      key: _scaffoldKey,
      // Members open from the room header's overflow menu, not a swipe.
      endDrawerEnableOpenDragGesture: false,
      endDrawer: room != null && !inlineMembers
          ? Drawer(width: 240, child: MemberPanel(room: room))
          : null,
      body: Column(
        children: [
          EncryptionBanner(client: client, onTap: _openEncryption),
          Expanded(
            child: Row(
              children: [
                SizedBox(width: _listWidth, child: _roomList()),
                Expanded(
                  child: room == null
                      ? const _NoRoomSelected()
                      : RoomView(
                          key: ValueKey(room.id),
                          room: room,
                          onLeft: _closeRoom,
                          onSearch: () => _openSearch(room: room),
                          jumpTo: _jumpFor(room),
                          membersShown: inlineMembers && _membersOpen,
                          onToggleMembers: inlineMembers
                              ? () =>
                                    setState(() => _membersOpen = !_membersOpen)
                              : () =>
                                    _scaffoldKey.currentState?.openEndDrawer(),
                        ),
                ),
                if (room != null && inlineMembers && _membersOpen) ...[
                  VerticalDivider(width: 1, color: c.divider),
                  MemberPanel(room: room),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNarrow(Room? room, double width) {
    if (room == null) {
      return Scaffold(
        key: _scaffoldKey,
        body: Column(
          children: [
            EncryptionBanner(client: client, onTap: _openEncryption),
            Expanded(child: _roomList()),
          ],
        ),
      );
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
        endDrawer: Drawer(width: 260, child: MemberPanel(room: room)),
        body: Column(
          children: [
            EncryptionBanner(client: client, onTap: _openEncryption),
            Expanded(
              child: RoomView(
                key: ValueKey(room.id),
                room: room,
                onLeft: _closeRoom,
                onSearch: () => _openSearch(room: room),
                jumpTo: _jumpFor(room),
                leading: IconButton(
                  tooltip: 'Back to rooms',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _roomId = null),
                ),
                onToggleMembers: () =>
                    _scaffoldKey.currentState?.openEndDrawer(),
              ),
            ),
          ],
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
