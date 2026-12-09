import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../messages/message_list.dart';
import '../messages/message_row.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// Rooms the user has left (or was removed from) and hasn't forgotten:
/// read their last messages, rejoin, or forget them for good. Returns the
/// ID of a rejoined room, to open it.
Future<String?> showArchivedRooms(BuildContext context, Client client) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ArchivedRoomsPage(client: client)),
    );

class ArchivedRoomsPage extends StatefulWidget {
  final Client client;

  const ArchivedRoomsPage({required this.client, super.key});

  @override
  State<ArchivedRoomsPage> createState() => _ArchivedRoomsPageState();
}

class _ArchivedRoomsPageState extends State<ArchivedRoomsPage> {
  List<ArchivedRoom>? _rooms;
  String? _error;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rooms = await client.loadArchiveWithTimeline();
      rooms.sort((a, b) => _lastTime(b).compareTo(_lastTime(a)));
      if (mounted) setState(() => _rooms = rooms);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  static DateTime _lastTime(ArchivedRoom r) =>
      r.timeline.events.firstOrNull?.originServerTs ??
      DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _open(ArchivedRoom r) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ArchivedRoomView(client: client, archived: r),
      ),
    );
    if (!mounted) return;
    if (result == _forgotten) {
      setState(() => _rooms?.remove(r));
    } else if (result != null) {
      Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final rooms = _rooms;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Archived rooms'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Text('Could not load archived rooms: $_error'))
          : rooms == null
          ? const Center(child: CircularProgressIndicator())
          : rooms.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Rooms you leave show up here until you forget them.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted),
                ),
              ),
            )
          : ListView.builder(
              itemCount: rooms.length,
              itemBuilder: (context, i) {
                final r = rooms[i];
                final room = r.room;
                final name = room.getLocalizedDisplayname();
                final last = r.timeline.events.firstOrNull;
                return ListTile(
                  leading: MxcAvatar(
                    client: client,
                    mxc: room.avatar,
                    name: name,
                    size: 44,
                    radius: room.isDirectChat ? null : 12,
                  ),
                  title: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (room.isSpace) 'Space',
                      leftReason(room),
                      if (last != null) _date(last.originServerTs),
                    ].join(' · '),
                    style: TextStyle(color: c.muted),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(r),
                );
              },
            ),
    );
  }
}

const _forgotten = '\u0000forgotten';

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Why the user is no longer in [room]: they left, were removed or banned.
String leftReason(Room room) {
  final me = room.getState(EventTypes.RoomMember, room.client.userID!);
  final membership = me?.content.tryGet<String>('membership');
  final byOther = me != null && me.senderId != room.client.userID;
  return switch (membership) {
    'ban' => 'You were banned',
    'leave' when byOther => 'You were removed',
    _ => 'You left',
  };
}

/// A left room's last messages, read-only, with Rejoin and Forget.
class ArchivedRoomView extends StatefulWidget {
  final Client client;
  final ArchivedRoom archived;

  const ArchivedRoomView({
    required this.client,
    required this.archived,
    super.key,
  });

  @override
  State<ArchivedRoomView> createState() => _ArchivedRoomViewState();
}

class _ArchivedRoomViewState extends State<ArchivedRoomView> {
  final _scroll = ScrollController();
  final _jumper = MessageJumper();
  bool _loadingHistory = false;
  bool _busy = false;

  Room get room => widget.archived.room;
  Timeline get timeline => widget.archived.timeline;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _loadHistory() async {
    if (_loadingHistory || !timeline.canRequestHistory) return;
    setState(() => _loadingHistory = true);
    try {
      await timeline.requestHistory();
    } catch (e) {
      _snack('Could not load older messages: $e');
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _rejoin() async {
    setState(() => _busy = true);
    try {
      final via = {?room.getState(EventTypes.RoomCreate)?.senderId.domain}
          .toList();
      final id = await widget.client.joinRoom(room.id, via: via);
      await widget.client.waitForRoomInSync(id, join: true);
      if (mounted) Navigator.of(context).pop(id);
    } on MatrixException catch (e) {
      _snack('Could not rejoin: ${e.errorMessage}');
    } catch (e) {
      _snack('Could not rejoin: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Forget ${room.getLocalizedDisplayname()}?'),
        content: const Text(
          'It disappears from your archive and you lose its history on '
          'this account. You can still rejoin later if the room lets you.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: DampColors.of(context).danger,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await widget.client.forgetRoom(room.id);
      if (mounted) Navigator.of(context).pop(_forgotten);
    } catch (e) {
      _snack('Could not forget: $e');
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    final events = timeline.events
        .where((e) => timelineEventTypes.contains(e.type) && !e.redacted)
        .where(
          (e) =>
              e.relationshipType != RelationshipTypes.edit &&
              e.relationshipType != RelationshipTypes.thread &&
              e.relationshipType != RelationshipTypes.reference,
        )
        .toList();
    final scope = MessageListScope(
      timeline: timeline,
      onReply: (_) => _snack('Rejoin to reply'),
      onOpenThread: null,
      onJumpTo: (_) {},
    );
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: Text(name)),
      body: Column(
        children: [
          Expanded(
            child: MessageList(
              events: events,
              scope: scope,
              controller: _scroll,
              jumper: _jumper,
              top: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: !timeline.canRequestHistory
                      ? Text(
                          'No older messages',
                          style: TextStyle(color: c.muted),
                        )
                      : _loadingHistory
                      ? const CircularProgressIndicator()
                      : TextButton(
                          onPressed: _loadHistory,
                          child: const Text('Load older messages'),
                        ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: c.sidebar,
                border: Border(top: BorderSide(color: c.divider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${leftReason(room)}. Only messages from before then '
                      'are shown.',
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: c.danger),
                    onPressed: _busy ? null : _forget,
                    child: const Text('Forget'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: _busy ? null : _rejoin,
                    child: const Text('Rejoin'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
