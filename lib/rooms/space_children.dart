import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../calls/rtc_membership.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// The rooms and subspaces in a space, from its m.space.child state events:
/// list them in the space's order, add an existing room, create a new one,
/// mark rooms as suggested, reorder them, and remove them. Changes need
/// permission to send m.space.child in the space.
class SpaceChildrenList extends StatefulWidget {
  final Room space;
  final void Function(String message) onMessage;

  const SpaceChildrenList({
    required this.space,
    required this.onMessage,
    super.key,
  });

  @override
  State<SpaceChildrenList> createState() => _SpaceChildrenListState();
}

/// One m.space.child entry.
class _Child {
  final String roomId;
  final Map<String, Object?> content;
  final DateTime? sentAt;

  _Child(this.roomId, this.content, this.sentAt);

  List<String> get via =>
      (content['via'] as List?)?.whereType<String>().toList() ?? const [];

  bool get suggested => content['suggested'] == true;

  /// The `order` key, or null when it's missing or invalid per the spec
  /// (only printable ASCII, at most 50 characters).
  String? get order {
    final o = content['order'];
    if (o is! String || o.isEmpty || !isValidSpaceOrder(o)) return null;
    return o;
  }
}

bool isValidSpaceOrder(String o) =>
    o.length <= 50 && o.codeUnits.every((c) => c >= 0x20 && c <= 0x7E);

const _minChar = 0x21; // '!'
const _maxChar = 0x7E; // '~'

/// An `order` key that sorts strictly between [lo] and [hi] (null for an
/// open end), or null if there's no such key within 50 characters.
String? orderBetween(String? lo, String? hi) {
  final low = lo ?? '';
  final out = StringBuffer();
  var hiOpen = hi == null;
  for (var i = 0; out.length < 50; i++) {
    final a = i < low.length ? low.codeUnitAt(i) : _minChar - 1;
    final b = !hiOpen && i < hi!.length ? hi.codeUnitAt(i) : _maxChar + 1;
    if (a == b) {
      out.writeCharCode(a);
      continue;
    }
    final mid = (a + b) ~/ 2;
    // Never end on the lowest character, so there's always room before it.
    if (mid > a && mid < b && mid > _minChar) {
      out.writeCharCode(mid);
      final key = out.toString();
      final above = lo == null || key.compareTo(lo) > 0;
      final below = hi == null || key.compareTo(hi) < 0;
      return above && below ? key : null;
    }
    // No room at this position: keep the low side and go one deeper.
    final keep = a < _minChar ? _minChar : a;
    out.writeCharCode(keep);
    if (keep < b) hiOpen = true;
  }
  return null;
}

/// [n] evenly spaced two-character order keys.
List<String> spacedOrders(int n) {
  const range = 94 * 94;
  return [
    for (var i = 0; i < n; i++)
      () {
        final v = (i + 1) * range ~/ (n + 1);
        return String.fromCharCodes([_minChar + v ~/ 94, _minChar + v % 94]);
      }(),
  ];
}

class _SpaceChildrenListState extends State<SpaceChildrenList> {
  /// Names and avatars of children the user hasn't joined, from the
  /// server's space hierarchy.
  Map<String, SpaceRoomsChunk$2> _summaries = {};
  bool _busy = false;

  Room get space => widget.space;
  Client get client => space.client;

  @override
  void initState() {
    super.initState();
    _loadSummaries();
  }

  Future<void> _loadSummaries() async {
    try {
      final res = await client.getSpaceHierarchy(space.id, maxDepth: 1);
      if (!mounted) return;
      setState(() {
        _summaries = {for (final r in res.rooms) r.roomId: r};
      });
    } catch (e) {
      Logs().w('Could not load the hierarchy of ${space.id}', e);
    }
  }

  String _error(Object e) => e is MatrixException ? e.errorMessage : '$e';

  /// Children in the spec's order: those with an `order` first, sorted by
  /// it; then by when the m.space.child event was sent; then by room ID.
  List<_Child> _children() {
    final states = space.states[EventTypes.SpaceChild] ?? {};
    final list = <_Child>[];
    for (final e in states.entries) {
      final via = e.value.content['via'];
      if (via is! List || via.isEmpty) continue; // removed child
      final ev = e.value;
      list.add(
        _Child(e.key, ev.content, ev is Event ? ev.originServerTs : null),
      );
    }
    list.sort((a, b) {
      final oa = a.order, ob = b.order;
      if (oa != null && ob != null && oa != ob) return oa.compareTo(ob);
      if (oa != null && ob == null) return -1;
      if (oa == null && ob != null) return 1;
      final ta = a.sentAt, tb = b.sentAt;
      if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
      return a.roomId.compareTo(b.roomId);
    });
    return list;
  }

  Future<void> _write(String roomId, Map<String, Object?> content) => client
      .setRoomStateWithKey(space.id, EventTypes.SpaceChild, roomId, content);

  Future<void> _guard(String what, Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      widget.onMessage('Could not $what: ${_error(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setSuggested(_Child child, bool suggested) => _guard(
    'change the room',
    () => _write(child.roomId, {...child.content, 'suggested': suggested}),
  );

  /// Moves the child at [from] to [to], writing as few `order` keys as it
  /// can: just the moved room's when its new neighbours both have one.
  Future<void> _move(List<_Child> children, int from, int to) =>
      _guard('reorder the rooms', () async {
        final list = [...children];
        final moved = list.removeAt(from);
        list.insert(to, moved);
        final before = to > 0 ? list[to - 1] : null;
        final after = to < list.length - 1 ? list[to + 1] : null;
        final neighboursOrdered =
            (before == null || before.order != null) &&
            (after == null || after.order != null);
        final key = neighboursOrdered
            ? orderBetween(before?.order, after?.order)
            : null;
        if (key != null) {
          await _write(moved.roomId, {...moved.content, 'order': key});
          return;
        }
        // Give every room a fresh, evenly spaced key.
        final keys = spacedOrders(list.length);
        for (var i = 0; i < list.length; i++) {
          if (list[i].order == keys[i]) continue;
          await _write(list[i].roomId, {...list[i].content, 'order': keys[i]});
        }
      });

  Future<void> _remove(_Child child, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove $name from the space?'),
        content: const Text(
          'The room itself stays, and its members keep their membership. '
          "It just won't be listed in this space anymore.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _guard('remove the room', () async {
      await _write(child.roomId, {});
      // Also drop the room's pointer back to this space, if we're allowed.
      final room = client.getRoomById(child.roomId);
      if (room != null &&
          room.membership == Membership.join &&
          room.getState(EventTypes.SpaceParent, space.id) != null &&
          room.canChangeStateEvent(EventTypes.SpaceParent)) {
        try {
          await client.setRoomStateWithKey(
            room.id,
            EventTypes.SpaceParent,
            space.id,
            {},
          );
        } catch (e) {
          Logs().w('Could not remove m.space.parent from ${room.id}', e);
        }
      }
    });
  }

  Future<void> _join(_Child child) => _guard('join', () async {
    await client.joinRoom(child.roomId, via: child.via);
  });

  /// The `order` for a room added after all [children], or null when some
  /// child has no order (then the new one sorts last anyway).
  String? _orderAfter(List<_Child> children) {
    if (children.isEmpty || children.any((c) => c.order == null)) return null;
    final last = children
        .map((c) => c.order!)
        .reduce((a, b) => b.compareTo(a) > 0 ? b : a);
    return orderBetween(last, null);
  }

  /// Adds [roomId] as a child with [order], and points the room back at
  /// this space when the user may.
  Future<void> _addChild(String roomId, String? order) async {
    final via = [client.userID!.domain!];
    await _write(roomId, {'via': via, 'order': ?order});
    final room = client.getRoomById(roomId);
    if (room != null && room.canChangeStateEvent(EventTypes.SpaceParent)) {
      try {
        await client.setRoomStateWithKey(
          roomId,
          EventTypes.SpaceParent,
          space.id,
          {'via': via},
        );
      } catch (e) {
        Logs().w('Could not set m.space.parent on $roomId', e);
      }
    }
  }

  /// Spaces above this one, which can't be added as children.
  Set<String> _ancestors() {
    final out = <String>{space.id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final r in client.rooms) {
        if (!r.isSpace || out.contains(r.id)) continue;
        if (r.spaceChildren.any((c) => out.contains(c.roomId))) {
          grew = out.add(r.id) || grew;
        }
      }
    }
    return out;
  }

  Future<void> _addExisting(List<_Child> children) async {
    final taken = {...children.map((c) => c.roomId), ..._ancestors()};
    final candidates =
        client.rooms
            .where(
              (r) =>
                  r.membership == Membership.join &&
                  !r.isDirectChat &&
                  !taken.contains(r.id),
            )
            .toList()
          ..sort(
            (a, b) => a.getLocalizedDisplayname().toLowerCase().compareTo(
              b.getLocalizedDisplayname().toLowerCase(),
            ),
          );
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _PickRoomsDialog(client: client, rooms: candidates),
    );
    if (picked == null || picked.isEmpty) return;
    await _guard('add the room', () async {
      var order = _orderAfter(children);
      for (final id in picked) {
        await _addChild(id, order);
        if (order != null) order = orderBetween(order, null);
      }
    });
  }

  Future<void> _createRoom(List<_Child> children) async {
    final result = await showDialog<(String, bool)>(
      context: context,
      builder: (_) => const _CreateRoomDialog(),
    );
    if (result == null) return;
    final (name, spaceMembers) = result;
    final via = [client.userID!.domain!];
    await _guard('create the room', () async {
      final id = await client.createGroupChat(
        groupName: name,
        enableEncryption: true,
        powerLevelContentOverride: callPowerLevelOverride(),
        initialState: [
          StateEvent(
            type: EventTypes.SpaceParent,
            stateKey: space.id,
            content: {'via': via, 'canonical': true},
          ),
          if (spaceMembers)
            StateEvent(
              type: EventTypes.RoomJoinRules,
              content: {
                'join_rule': 'restricted',
                'allow': [
                  {'type': 'm.room_membership', 'room_id': space.id},
                ],
              },
            ),
        ],
      );
      await _addChild(id, _orderAfter(children));
      widget.onMessage('Created $name');
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final canManage = space.canChangeStateEvent(EventTypes.SpaceChild);
    final children = _children();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (children.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              'No rooms in this space yet.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
        for (var i = 0; i < children.length; i++)
          _row(c, children, i, canManage),
        if (canManage)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add),
                  label: const Text('Add existing room'),
                  onPressed: _busy ? null : () => _addExisting(children),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Create a room'),
                  onPressed: _busy ? null : () => _createRoom(children),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              "You don't have permission to change the rooms in this space.",
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
      ],
    );
  }

  Widget _row(DampColors c, List<_Child> children, int i, bool canManage) {
    final child = children[i];
    final room = client.getRoomById(child.roomId);
    final joined = room != null && room.membership == Membership.join;
    final summary = _summaries[child.roomId];
    final isSpace =
        room?.isSpace ?? summary?.roomType == RoomCreationTypes.mSpace;
    final name = joined
        ? room.getLocalizedDisplayname()
        : summary?.name ?? summary?.canonicalAlias ?? child.roomId;
    final avatar = joined ? room.avatar : summary?.avatarUrl;
    final details = [
      if (isSpace) 'Space',
      if (child.suggested) 'Suggested',
      if (!joined) "You're not in it",
      if (joined && !isSpace)
        _members(room.summary.mJoinedMemberCount ?? 0)
      else if (!joined && summary != null)
        _members(summary.numJoinedMembers),
    ];
    return ListTile(
      leading: MxcAvatar(
        client: client,
        mxc: avatar,
        name: name,
        size: 36,
        radius: 10,
      ),
      title: Row(
        children: [
          Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
          if (child.suggested) ...[
            const SizedBox(width: 6),
            Icon(Icons.star, size: 16, color: c.accent),
          ],
        ],
      ),
      subtitle: Text(details.join(' · ')),
      trailing: PopupMenuButton<void>(
        enabled: !_busy,
        icon: Icon(Icons.more_vert, color: c.muted),
        itemBuilder: (_) => [
          if (!joined)
            PopupMenuItem(onTap: () => _join(child), child: const Text('Join')),
          if (canManage) ...[
            PopupMenuItem(
              onTap: () => _setSuggested(child, !child.suggested),
              child: Text(
                child.suggested ? 'Unmark as suggested' : 'Mark as suggested',
              ),
            ),
            if (i > 0)
              PopupMenuItem(
                onTap: () => _move(children, i, i - 1),
                child: const Text('Move up'),
              ),
            if (i < children.length - 1)
              PopupMenuItem(
                onTap: () => _move(children, i, i + 1),
                child: const Text('Move down'),
              ),
            PopupMenuItem(
              onTap: () => _remove(child, name),
              child: Text(
                'Remove from space',
                style: TextStyle(color: c.danger),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _members(int n) => n == 1 ? '1 member' : '$n members';

class _PickRoomsDialog extends StatefulWidget {
  final Client client;
  final List<Room> rooms;

  const _PickRoomsDialog({required this.client, required this.rooms});

  @override
  State<_PickRoomsDialog> createState() => _PickRoomsDialogState();
}

class _PickRoomsDialogState extends State<_PickRoomsDialog> {
  final _picked = <String>{};
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final shown = widget.rooms
        .where(
          (r) => r.getLocalizedDisplayname().toLowerCase().contains(_filter),
        )
        .toList();
    return AlertDialog(
      title: const Text('Add rooms to the space'),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search your rooms',
                ),
                onChanged: (v) =>
                    setState(() => _filter = v.trim().toLowerCase()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        'No other rooms to add.',
                        style: TextStyle(color: c.muted),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final r in shown)
                          CheckboxListTile(
                            value: _picked.contains(r.id),
                            onChanged: (v) => setState(
                              () => v == true
                                  ? _picked.add(r.id)
                                  : _picked.remove(r.id),
                            ),
                            secondary: MxcAvatar(
                              client: widget.client,
                              mxc: r.avatar,
                              name: r.getLocalizedDisplayname(),
                              size: 32,
                              radius: 9,
                            ),
                            title: Text(
                              r.getLocalizedDisplayname(),
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: r.isSpace ? const Text('Space') : null,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(context, _picked),
          child: Text(_picked.length > 1 ? 'Add ${_picked.length}' : 'Add'),
        ),
      ],
    );
  }
}

class _CreateRoomDialog extends StatefulWidget {
  const _CreateRoomDialog();

  @override
  State<_CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<_CreateRoomDialog> {
  final _name = TextEditingController();
  bool _spaceMembers = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, (name, _spaceMembers));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create a room in this space'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Room name'),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Space members can join'),
            subtitle: Text(
              _spaceMembers
                  ? 'Anyone in this space can find and join it.'
                  : 'Only people you invite can join.',
            ),
            value: _spaceMembers,
            onChanged: (v) => setState(() => _spaceMembers = v),
          ),
          const SizedBox(height: 4),
          const Text('The room is end-to-end encrypted.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}
