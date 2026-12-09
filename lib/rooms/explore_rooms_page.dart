import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'knocks.dart';

/// What's known about a room the user isn't in yet: from the room
/// directory or the room summary API (`/room_summary`).
class RoomPreviewInfo {
  final String roomId;
  final String? alias;
  final String? name;
  final String? topic;
  final Uri? avatar;
  final int? members;
  final String? joinRule;
  final String? roomType;
  final bool worldReadable;
  final Membership? membership;

  /// Servers to join through, for rooms given by ID.
  final List<String>? via;

  const RoomPreviewInfo({
    required this.roomId,
    this.alias,
    this.name,
    this.topic,
    this.avatar,
    this.members,
    this.joinRule,
    this.roomType,
    this.worldReadable = false,
    this.membership,
    this.via,
  });

  factory RoomPreviewInfo.fromChunk(PublishedRoomsChunk c, {String? server}) =>
      RoomPreviewInfo(
        roomId: c.roomId,
        alias: c.canonicalAlias,
        name: c.name,
        topic: c.topic,
        avatar: c.avatarUrl,
        members: c.numJoinedMembers,
        joinRule: c.joinRule,
        roomType: c.roomType,
        worldReadable: c.worldReadable,
        via: server == null ? null : [server],
      );

  factory RoomPreviewInfo.fromSummary(
    GetRoomSummaryResponse$3 s, {
    List<String>? via,
  }) => RoomPreviewInfo(
    roomId: s.roomId,
    alias: s.canonicalAlias,
    name: s.name,
    topic: s.topic,
    avatar: s.avatarUrl,
    members: s.numJoinedMembers,
    joinRule: s.joinRule,
    roomType: s.roomType,
    worldReadable: s.worldReadable,
    membership: s.membership,
    via: via,
  );

  String get displayName => name ?? alias ?? roomId;
  bool get isSpace => roomType == 'm.space';

  /// The address to join or knock with: the alias when there is one, so
  /// the server can find the room on other homeservers.
  String get address => alias ?? roomId;
}

/// Looks up a room by address or ID without joining it (`/room_summary`,
/// Matrix 1.15). Null when the server can't tell (older servers, or rooms
/// that don't allow previews).
Future<RoomPreviewInfo?> fetchRoomPreview(
  Client client,
  String roomIdOrAlias, {
  List<String>? via,
}) async {
  try {
    final summary = await client.getRoomSummary(roomIdOrAlias, via: via);
    return RoomPreviewInfo.fromSummary(summary, via: via);
  } catch (e) {
    Logs().d('No room summary for $roomIdOrAlias', e);
    return null;
  }
}

/// Explore the public room directory of the user's homeserver (or another
/// one): search, then preview, join or ask to join. Returns the ID of a
/// room the user joined, to open it.
Future<String?> showExploreRooms(BuildContext context, Client client) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ExploreRoomsPage(client: client)),
    );

class ExploreRoomsPage extends StatefulWidget {
  final Client client;

  const ExploreRoomsPage({required this.client, super.key});

  @override
  State<ExploreRoomsPage> createState() => _ExploreRoomsPageState();
}

class _ExploreRoomsPageState extends State<ExploreRoomsPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  /// Null = the user's own homeserver.
  String? _server;
  final _rooms = <PublishedRoomsChunk>[];
  String? _nextBatch;
  int? _total;
  bool _loading = false;
  String? _error;

  /// Bumped on every new search so late pages of an old one are dropped.
  int _generation = 0;

  Client get client => widget.client;
  String get _serverName => _server ?? client.userID?.domain ?? 'your server';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _loadMore();
    });
    _search.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 350), _reload);
    });
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reload() {
    _generation++;
    setState(() {
      _rooms.clear();
      _nextBatch = null;
      _total = null;
      _error = null;
    });
    _loadMore(first: true);
  }

  Future<void> _loadMore({bool first = false}) async {
    if (_loading || (!first && _nextBatch == null)) return;
    final gen = _generation;
    setState(() => _loading = true);
    try {
      final term = _search.text.trim();
      final res = await client.queryPublicRooms(
        server: _server,
        limit: 30,
        since: first ? null : _nextBatch,
        filter: term.isEmpty
            ? null
            : PublicRoomQueryFilter(genericSearchTerm: term),
      );
      if (gen != _generation || !mounted) return;
      setState(() {
        _rooms.addAll(res.chunk);
        _nextBatch = res.nextBatch;
        _total = res.totalRoomCountEstimate;
      });
    } on MatrixException catch (e) {
      if (gen == _generation && mounted) {
        setState(() => _error = e.errorMessage);
      }
    } catch (e) {
      if (gen == _generation && mounted) setState(() => _error = '$e');
    } finally {
      if (gen == _generation && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickServer() async {
    final controller = TextEditingController(text: _server ?? '');
    final server = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Browse another server'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: 'Server name',
            hintText: 'matrix.org',
            helperText:
                'Leave empty for your own server (${client.userID?.domain}).',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Browse'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (server == null) return;
    _server = server.isEmpty || server == client.userID?.domain ? null : server;
    _reload();
  }

  Future<void> _open(RoomPreviewInfo info) async {
    final joined = await showRoomPreviewSheet(context, client, info);
    if (joined != null && mounted) Navigator.of(context).pop(joined);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final term = _search.text.trim();
    final looksLikeAddress =
        (term.startsWith('#') || term.startsWith('!')) && term.contains(':');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore rooms'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.dns_outlined, size: 18),
            label: Text(_serverName),
            onPressed: _pickServer,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.search),
                    hintText:
                        'Search rooms on $_serverName, or type an address',
                  ),
                ),
              ),
              _PendingKnocksList(client: client),
              if (looksLikeAddress)
                ListTile(
                  leading: const Icon(Icons.travel_explore),
                  title: Text('Open $term'),
                  subtitle: const Text('Preview this room by its address'),
                  onTap: () async {
                    final preview = await fetchRoomPreview(client, term);
                    if (!mounted) return;
                    await _open(preview ?? RoomPreviewInfo(roomId: term));
                  },
                ),
              if (_total != null && _rooms.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                  child: Text(
                    'About $_total public rooms',
                    style: TextStyle(color: c.muted, fontSize: 12.5),
                  ),
                ),
              Expanded(
                child: _error != null && _rooms.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Could not load rooms from $_serverName: $_error',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : !_loading && _rooms.isEmpty
                    ? Center(
                        child: Text(
                          term.isEmpty
                              ? '$_serverName has no public rooms listed.'
                              : 'No public rooms match "$term".',
                          style: TextStyle(color: c.muted),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        itemCount: _rooms.length + (_loading ? 1 : 0),
                        itemBuilder: (context, i) {
                          if (i == _rooms.length) {
                            return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }
                          final info = RoomPreviewInfo.fromChunk(
                            _rooms[i],
                            server: _server,
                          );
                          return _DirectoryTile(
                            client: client,
                            info: info,
                            onTap: () => _open(info),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DirectoryTile extends StatelessWidget {
  final Client client;
  final RoomPreviewInfo info;
  final VoidCallback onTap;

  const _DirectoryTile({
    required this.client,
    required this.info,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final joined =
        client.getRoomById(info.roomId)?.membership == Membership.join;
    return ListTile(
      onTap: onTap,
      leading: MxcAvatar(
        client: client,
        mxc: info.avatar,
        name: info.displayName,
        size: 44,
        radius: info.isSpace ? 10 : null,
      ),
      title: Text(
        info.displayName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (info.alias != null && info.alias != info.name) info.alias!,
          if (info.topic != null && info.topic!.trim().isNotEmpty)
            info.topic!.trim(),
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.people_outline, size: 15, color: c.muted),
              const SizedBox(width: 3),
              Text(
                '${info.members ?? 0}',
                style: TextStyle(color: c.muted, fontSize: 12.5),
              ),
            ],
          ),
          if (joined)
            Text('Joined', style: TextStyle(color: c.success, fontSize: 12))
          else if (isKnockable(info.joinRule))
            Text('Ask to join', style: TextStyle(color: c.muted, fontSize: 12))
          else if (info.isSpace)
            Text('Space', style: TextStyle(color: c.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Rooms the user has asked to join, with a way to withdraw each request.
class _PendingKnocksList extends StatelessWidget {
  final Client client;
  const _PendingKnocksList({required this.client});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final knocks = PendingKnocks.of(client);
    return ValueListenableBuilder<List<PendingKnock>>(
      valueListenable: knocks,
      builder: (context, list, _) {
        if (list.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
              child: Text(
                'WAITING TO BE LET IN',
                style: TextStyle(
                  color: c.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            for (final k in list)
              ListTile(
                dense: true,
                leading: MxcAvatar(
                  client: client,
                  mxc: k.avatar,
                  name: k.displayName,
                  size: 32,
                ),
                title: Text(k.displayName),
                subtitle: const Text('Request sent'),
                trailing: TextButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await knocks.cancel(k.roomId);
                    } catch (e) {
                      messenger.showSnackBar(
                        SnackBar(content: Text('Could not cancel: $e')),
                      );
                    }
                  },
                  child: const Text('Cancel request'),
                ),
              ),
            Divider(height: 1, color: c.divider),
          ],
        );
      },
    );
  }
}

/// A sheet about a room the user may not be in: name, topic, members, and
/// Join, Ask to join, or Open. Returns the room ID once joined (or when
/// already joined), to open it.
Future<String?> showRoomPreviewSheet(
  BuildContext context,
  Client client,
  RoomPreviewInfo info,
) {
  final c = DampColors.of(context);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _RoomPreviewSheet(client: client, info: info),
  );
}

class _RoomPreviewSheet extends StatefulWidget {
  final Client client;
  final RoomPreviewInfo info;

  const _RoomPreviewSheet({required this.client, required this.info});

  @override
  State<_RoomPreviewSheet> createState() => _RoomPreviewSheetState();
}

class _RoomPreviewSheetState extends State<_RoomPreviewSheet> {
  late RoomPreviewInfo _info = widget.info;
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    // The directory doesn't say whether we're already in or have knocked;
    // the summary API does (and fills in what the directory left out).
    fetchRoomPreview(client, _info.address, via: _info.via).then((p) {
      if (p != null && mounted) {
        setState(
          () => _info = RoomPreviewInfo(
            roomId: p.roomId,
            alias: p.alias ?? _info.alias,
            name: p.name ?? _info.name,
            topic: p.topic ?? _info.topic,
            avatar: p.avatar ?? _info.avatar,
            members: p.members,
            joinRule: p.joinRule ?? _info.joinRule,
            roomType: p.roomType ?? _info.roomType,
            worldReadable: p.worldReadable,
            membership: p.membership,
            via: _info.via,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on MatrixException catch (e) {
      if (mounted) setState(() => _error = e.errorMessage);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() => _run(() async {
    final id = await client.joinRoom(_info.address, via: _info.via);
    await client.waitForRoomInSync(id, join: true);
    if (mounted) Navigator.pop(context, id);
  });

  Future<void> _knock() => _run(() async {
    await PendingKnocks.of(client).knock(
      _info.address,
      via: _info.via,
      reason: _reason.text.trim(),
      name: _info.name,
      alias: _info.alias,
      avatar: _info.avatar,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Asked to join ${_info.displayName}. You\'ll get an invite once '
          'someone lets you in.',
        ),
      ),
    );
    Navigator.pop(context);
  });

  Future<void> _cancelKnock() =>
      _run(() => PendingKnocks.of(client).cancel(_info.roomId));

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final info = _info;
    final joined =
        client.getRoomById(info.roomId)?.membership == Membership.join ||
        info.membership == Membership.join;
    final invited =
        client.getRoomById(info.roomId)?.membership == Membership.invite ||
        info.membership == Membership.invite;
    return ValueListenableBuilder<List<PendingKnock>>(
      valueListenable: PendingKnocks.of(client),
      builder: (context, knocks, _) {
        final knocked =
            info.membership == Membership.knock ||
            knocks.any((k) => k.roomId == info.roomId);
        final knockable = isKnockable(info.joinRule);
        final open =
            info.joinRule == null ||
            info.joinRule == JoinRules.public.text ||
            info.joinRule == 'restricted';
        final Widget action;
        if (joined) {
          action = FilledButton(
            onPressed: () => Navigator.pop(context, info.roomId),
            child: const Text('Open'),
          );
        } else if (invited) {
          action = FilledButton(
            onPressed: _busy ? null : _join,
            child: const Text('Accept invite'),
          );
        } else if (knocked) {
          action = OutlinedButton(
            onPressed: _busy ? null : _cancelKnock,
            child: const Text('Cancel request to join'),
          );
        } else if (knockable) {
          action = FilledButton(
            onPressed: _busy ? null : _knock,
            child: const Text('Ask to join'),
          );
        } else {
          action = FilledButton(
            onPressed: _busy ? null : _join,
            child: Text(info.isSpace ? 'Join space' : 'Join'),
          );
        }
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: MxcAvatar(
                    client: client,
                    mxc: info.avatar,
                    name: info.displayName,
                    size: 72,
                    radius: info.isSpace ? 16 : null,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  info.displayName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (info.alias != null && info.alias != info.displayName)
                  SelectableText(
                    info.alias!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.muted),
                  ),
                const SizedBox(height: 6),
                Text(
                  [
                    if (info.isSpace) 'Space',
                    if (info.members != null)
                      '${info.members} ${info.members == 1 ? 'member' : 'members'}',
                    if (knockable)
                      'Ask to join'
                    else if (info.joinRule == 'restricted')
                      'Members of a space can join'
                    else if (info.joinRule == JoinRules.public.text)
                      'Anyone can join',
                  ].join(' · '),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
                if (info.topic != null && info.topic!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(info.topic!.trim(), style: TextStyle(color: c.text)),
                ],
                if (knockable && !joined && !knocked && !invited) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _reason,
                    maxLines: 3,
                    minLines: 1,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Message to the room (optional)',
                      helperText: 'Admins see this with your request to join.',
                    ),
                  ),
                ],
                if (knocked && !joined)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'You asked to join. Someone in the room needs to let '
                      'you in.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                if (!open && !knockable && !joined && !invited)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'This room is invite-only. Joining will probably fail '
                      'unless someone invites you.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!, style: TextStyle(color: c.danger)),
                  ),
                const SizedBox(height: 16),
                if (_busy) const LinearProgressIndicator(),
                action,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Joins a room or space typed as an address or ID. Rooms that need asking
/// (knock) open the preview sheet instead, with "Ask to join". Returns the
/// joined room's ID, or null.
Future<String?> joinByAddress(
  BuildContext context,
  Client client,
  String address,
) async {
  final preview = await fetchRoomPreview(client, address);
  if (preview != null && isKnockable(preview.joinRule)) {
    if (!context.mounted) return null;
    return showRoomPreviewSheet(context, client, preview);
  }
  try {
    final id = await client.joinRoom(address);
    await client.waitForRoomInSync(id, join: true);
    return id;
  } on MatrixException catch (e) {
    // Servers without /room_summary: a failed join on a knock room still
    // leaves asking as the way in.
    if (e.error == MatrixError.M_FORBIDDEN && context.mounted) {
      return showRoomPreviewSheet(
        context,
        client,
        preview ?? RoomPreviewInfo(roomId: address, joinRule: 'knock'),
      );
    }
    rethrow;
  }
}
