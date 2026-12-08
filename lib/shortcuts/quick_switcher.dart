import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../home/room_preview.dart';
import '../home/spaces.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import '../widgets/hover_ink.dart';

/// Opens the Ctrl/⌘+K quick switcher and returns the room or space picked.
Future<Room?> showQuickSwitcher(
  BuildContext context,
  Client client, {
  String? currentRoomId,
}) => showDialog<Room>(
  context: context,
  builder: (_) => _QuickSwitcher(client: client, currentRoomId: currentRoomId),
);

const _rowHeight = 52.0;
const _maxResults = 50;

class _QuickSwitcher extends StatefulWidget {
  final Client client;
  final String? currentRoomId;

  const _QuickSwitcher({required this.client, this.currentRoomId});

  @override
  State<_QuickSwitcher> createState() => _QuickSwitcherState();
}

class _QuickSwitcherState extends State<_QuickSwitcher> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  int _selected = 0;
  late List<Room> _results;

  /// Room id → the name of a space it sits in, for the subtitle.
  late final Map<String, String> _spaceOf = {
    for (final s in widget.client.joinedSpaces)
      for (final c in s.spaceChildren)
        if (c.roomId != null) c.roomId!: s.getLocalizedDisplayname(),
  };

  @override
  void initState() {
    super.initState();
    _results = _search('');
    _query.addListener(() {
      setState(() {
        _results = _search(_query.text);
        _selected = 0;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Rooms, people and spaces matching [raw]. A leading `#` limits it to
  /// rooms, `@` to direct chats and `*` to spaces. With no text, the most
  /// recently active rooms (unread first), leaving out the one open now.
  List<Room> _search(String raw) {
    var q = raw.trim().toLowerCase();
    bool Function(Room) kind = (_) => true;
    if (q.startsWith('#')) {
      kind = (r) => !r.isSpace && !r.isDirectChat;
    } else if (q.startsWith('@')) {
      kind = (r) => r.isDirectChat;
    } else if (q.startsWith('*')) {
      kind = (r) => r.isSpace;
    }
    if (q.isNotEmpty && '#@*'.contains(q[0])) q = q.substring(1).trim();

    final candidates = widget.client.rooms
        .where(
          (r) =>
              r.membership == Membership.join ||
              r.membership == Membership.invite,
        )
        .where(kind);

    if (q.isEmpty) {
      final recent =
          candidates
              .where((r) => !r.isSpace || raw.trim() == '*')
              .where((r) => r.id != widget.currentRoomId)
              .toList()
            ..sort((a, b) {
              final ua = a.isUnreadOrInvited ? 0 : 1;
              final ub = b.isUnreadOrInvited ? 0 : 1;
              if (ua != ub) return ua.compareTo(ub);
              return roomActivityTime(b).compareTo(roomActivityTime(a));
            });
      return recent.take(_maxResults).toList();
    }

    final scored = <(int, Room)>[];
    for (final r in candidates) {
      final name = r.getLocalizedDisplayname().toLowerCase();
      final alias = (r.canonicalAlias).toLowerCase();
      final int score;
      if (name == q) {
        score = 0;
      } else if (name.startsWith(q)) {
        score = 1;
      } else if (name.split(RegExp(r'[\s\-_.]+')).any((w) => w.startsWith(q))) {
        score = 2;
      } else if (name.contains(q)) {
        score = 3;
      } else if (alias.contains(q)) {
        score = 4;
      } else {
        continue;
      }
      scored.add((score, r));
    }
    scored.sort((a, b) {
      final byScore = a.$1.compareTo(b.$1);
      if (byScore != 0) return byScore;
      return roomActivityTime(b.$2).compareTo(roomActivityTime(a.$2));
    });
    return scored.take(_maxResults).map((e) => e.$2).toList();
  }

  void _move(int delta) {
    if (_results.isEmpty) return;
    setState(() {
      _selected = (_selected + delta) % _results.length;
      if (_selected < 0) _selected += _results.length;
    });
    _reveal();
  }

  /// Scrolls the selected row into view.
  void _reveal() {
    if (!_scroll.hasClients) return;
    final top = _selected * _rowHeight;
    final view = _scroll.position.viewportDimension;
    final offset = _scroll.offset;
    if (top < offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  void _pick([int? index]) {
    final i = index ?? _selected;
    if (i < 0 || i >= _results.length) return;
    Navigator.of(context).pop(_results[i]);
  }

  String _subtitle(Room r) {
    if (r.membership == Membership.invite) return 'Invite';
    if (r.isSpace) return 'Space';
    if (r.isDirectChat) return 'Direct message';
    return _spaceOf[r.id] ?? 'Home';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Dialog(
      alignment: const Alignment(0, -0.5),
      backgroundColor: c.sidebar,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 480),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Where would you like to go?',
                style: TextStyle(
                  color: c.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1),
                  const SingleActivator(LogicalKeyboardKey.tab): () => _move(1),
                  const SingleActivator(
                    LogicalKeyboardKey.tab,
                    shift: true,
                  ): () =>
                      _move(-1),
                  const SingleActivator(LogicalKeyboardKey.enter): _pick,
                  const SingleActivator(LogicalKeyboardKey.numpadEnter): _pick,
                },
                child: TextField(
                  controller: _query,
                  autofocus: true,
                  style: TextStyle(color: c.text, fontSize: 16),
                  decoration: InputDecoration(
                    hintText: 'Search rooms, people and spaces',
                    filled: true,
                    fillColor: c.input,
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: _results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No matches',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.muted),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        shrinkWrap: true,
                        itemExtent: _rowHeight,
                        itemCount: _results.length,
                        itemBuilder: (context, i) => _ResultRow(
                          room: _results[i],
                          subtitle: _subtitle(_results[i]),
                          selected: i == _selected,
                          onTap: () => _pick(i),
                          onHover: () => setState(() => _selected = i),
                        ),
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                'Start with # for rooms, @ for people, * for spaces. '
                '↑↓ to move, Enter to open, Esc to close.',
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  final Room room;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onHover;

  const _ResultRow({
    required this.room,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.onHover,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    final unread = room.isUnreadOrInvited;
    final count = room.notificationCount;
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: Material(
        color: selected ? c.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          mouseCursor: clickCursor,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          // Hovering moves the selection instead.
          hoverColor: Colors.transparent,
          // The search field keeps focus; rows are picked with the mouse.
          canRequestFocus: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                MxcAvatar(
                  client: room.client,
                  mxc: room.avatar,
                  name: name,
                  size: 32,
                  radius: room.isDirectChat ? null : 8,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.text,
                          fontWeight: unread
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (count > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: room.highlightCount > 0 ? c.danger : c.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: TextStyle(
                        color: c.onAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else if (unread)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: c.text,
                      shape: BoxShape.circle,
                    ),
                  ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.keyboard_return, size: 16, color: c.muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
