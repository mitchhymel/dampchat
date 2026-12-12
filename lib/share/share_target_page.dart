import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/spaces.dart';
import '../media/pending_attachments.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import '../widgets/mxc_avatar.dart';
import 'share_history.dart';
import 'share_receiver.dart';

/// Asks where to send what another app shared: a searchable list of the
/// chats the user can write in, the ones shared to lately and often first.
/// Shows the shared files (any can be taken out) and the shared text, which
/// can be edited or have a message added. Returns the picked room and what
/// to put in its composer, or null if cancelled.
Future<(Room, SharedContent)?> showShareTarget(
  BuildContext context,
  Client client,
  SharedContent content,
) => Navigator.of(context).push<(Room, SharedContent)>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ShareTargetPage(client: client, content: content),
  ),
);

enum _Filter { all, people, rooms, space }

class ShareTargetPage extends StatefulWidget {
  final Client client;
  final SharedContent content;

  const ShareTargetPage({
    required this.client,
    required this.content,
    super.key,
  });

  @override
  State<ShareTargetPage> createState() => _ShareTargetPageState();
}

class _ShareTargetPageState extends State<ShareTargetPage> {
  late final _files = PendingAttachments(
    uploadLimit: () async => (await client.getConfig()).mUploadSize,
  )..add(widget.content.files);
  late final _message = TextEditingController(text: widget.content.text);
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  _Filter _filter = _Filter.all;
  Room? _space;
  Map<String, ({int count, DateTime last})> _history = const {};
  StreamSubscription<SyncUpdate>? _sync;

  Client get client => widget.client;

  /// How many shared-to chats get their own "Recent" section.
  static const _recentCount = 5;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _files.addListener(() => setState(() {}));
    ShareHistory.load(client.userID ?? '').then((h) {
      if (mounted) setState(() => _history = h);
    });
    // New chats and names as they sync.
    _sync = client.onSync.stream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sync?.cancel();
    _files.dispose();
    _message.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Chats the user can send messages in (no spaces).
  List<Room> _candidates() {
    final rooms = client.rooms
        .where(
          (r) =>
              !r.isSpace &&
              r.membership == Membership.join &&
              r.canSendDefaultMessages,
        )
        .toList();
    rooms.sort(
      (a, b) => b.latestEventReceivedTime.compareTo(a.latestEventReceivedTime),
    );
    return rooms;
  }

  List<Room> _filtered(List<Room> rooms, Map<String, Room> spaceOf) {
    Iterable<Room> out = switch (_filter) {
      _Filter.all => rooms,
      _Filter.people => rooms.where((r) => r.isDirectChat),
      _Filter.rooms => rooms.where((r) => !r.isDirectChat),
      _Filter.space => () {
        final inSpace = {
          for (final r in client.roomsInSpaceTree(_space!)) r.id,
        };
        return rooms.where((r) => inSpace.contains(r.id));
      }(),
    };
    final query = _search.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      out = out.where((r) {
        final dm = r.directChatMatrixID;
        return r.getLocalizedDisplayname().toLowerCase().contains(query) ||
            (r.canonicalAlias.toLowerCase().contains(query)) ||
            (dm != null && dm.toLowerCase().contains(query)) ||
            (spaceOf[r.id]?.getLocalizedDisplayname().toLowerCase().contains(
                  query,
                ) ??
                false);
      });
    }
    return out.toList();
  }

  void _pick(Room room) {
    final files = [for (final f in _files.items) f.source];
    unawaited(ShareHistory.record(client.userID ?? '', room.id));
    Navigator.of(context)
        .pop((room, SharedContent(files: files, text: _message.text.trim())));
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final spaceOf = client.topSpaceOfRooms();
    final all = _candidates();
    final shown = _filtered(all, spaceOf);
    final searching = _search.text.trim().isNotEmpty;

    // Recent: chats shared to before, best first, while not searching.
    final now = DateTime.now();
    final recent = searching || _filter != _Filter.all
        ? const <Room>[]
        : (shown.where((r) => _history.containsKey(r.id)).toList()..sort(
                (a, b) => ShareHistory.score(
                  _history[b.id]!,
                  now,
                ).compareTo(ShareHistory.score(_history[a.id]!, now)),
              ))
              .take(_recentCount)
              .toList();
    final recentIds = {for (final r in recent) r.id};
    final rest = shown.where((r) => !recentIds.contains(r.id)).toList();

    final nothingLeft = _files.isEmpty && _message.text.trim().isEmpty;

    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Share to…'),
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Material(
            color: c.sidebar,
            child: Column(
              children: [
                if (widget.content.files.isNotEmpty)
                  PendingAttachmentStrip(pending: _files),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: TextField(
                    controller: _message,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.notes, size: 20),
                      hintText: _files.isNotEmpty
                          ? 'Add a message (optional)'
                          : 'Message',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) {
                      if (shown.length == 1) _pick(shown.single);
                    },
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      hintText: 'Search chats and people',
                      border: const OutlineInputBorder(),
                      suffixIcon: searching
                          ? IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: _search.clear,
                            )
                          : null,
                    ),
                  ),
                ),
                _filters(c),
                Divider(height: 1, color: c.divider),
              ],
            ),
          ),
          Expanded(
            child: nothingLeft
                ? _empty(c, 'Nothing left to share.')
                : shown.isEmpty
                ? _empty(
                    c,
                    searching ? 'No chats match.' : 'No chats to share to.',
                  )
                : ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (recent.isNotEmpty) ...[
                        _header(c, 'Recent'),
                        for (final r in recent) _tile(c, r, spaceOf[r.id]),
                        _header(c, 'All chats'),
                      ],
                      for (final r in rest) _tile(c, r, spaceOf[r.id]),
                      const SizedBox(height: 16),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filters(DampColors c) {
    final spaces = client.topLevelSpaces;
    Widget pill(String label, bool selected, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        mouseCursor: clickCursor,
        selectedColor: c.accent,
        labelStyle: TextStyle(color: selected ? c.onAccent : c.text),
        onSelected: (_) => onTap(),
      ),
    );
    void set(_Filter f, [Room? space]) => setState(() {
      _filter = f;
      _space = space;
    });
    // Clipped so a chip taller than the row can't draw over the list.
    return SizedBox(
      height: 48,
      child: ListView(
        clipBehavior: Clip.hardEdge,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          pill('All', _filter == _Filter.all, () => set(_Filter.all)),
          pill('People', _filter == _Filter.people, () => set(_Filter.people)),
          pill('Rooms', _filter == _Filter.rooms, () => set(_Filter.rooms)),
          for (final s in spaces)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: MxcAvatar(
                  client: client,
                  mxc: s.avatar,
                  name: s.getLocalizedDisplayname(),
                  size: 20,
                  radius: 5,
                ),
                label: Text(s.getLocalizedDisplayname()),
                selected: _space?.id == s.id,
                showCheckmark: false,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                mouseCursor: clickCursor,
                selectedColor: c.accent,
                labelStyle: TextStyle(
                  color: _space?.id == s.id ? c.onAccent : c.text,
                ),
                onSelected: (_) => _space?.id == s.id
                    ? set(_Filter.all)
                    : set(_Filter.space, s),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(DampColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: c.muted,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
      ),
    ),
  );

  Widget _empty(DampColors c, String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: c.muted),
      ),
    ),
  );

  Widget _tile(DampColors c, Room room, Room? space) {
    final name = room.getLocalizedDisplayname();
    final dm = room.directChatMatrixID;
    final subtitle = [
      ?dm,
      if (dm == null && space != null) space.getLocalizedDisplayname(),
    ].join(' · ');
    return HoverInk(
      onTap: () => _pick(room),
      borderRadius: BorderRadius.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            MxcAvatar(
              client: client,
              mxc: room.avatar,
              name: name,
              size: 42,
              radius: room.isDirectChat ? null : 12,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: c.muted),
          ],
        ),
      ),
    );
  }
}
