import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/side_panel.dart';
import 'audio_player.dart';
import 'media_cache.dart';
import 'media_info.dart';
import 'media_pager_page.dart';
import 'message_media.dart' show MediaBadge, MediaErrorTile;
import 'save_attachment.dart';
import '../widgets/hover_ink.dart';

/// The tabs of [RoomMediaPage].
enum RoomMediaKind { visual, audio, file }

RoomMediaKind? _kindOf(Event e) {
  if (e.type != EventTypes.Message || e.redacted) return null;
  // An edit's new content repeats the file; the original is listed already.
  if (e.relationshipType == RelationshipTypes.edit) return null;
  if (e.content['url'] is! String && e.content['file'] is! Map) return null;
  return switch (e.messageType) {
    MessageTypes.Image || MessageTypes.Video => RoomMediaKind.visual,
    MessageTypes.Audio => RoomMediaKind.audio,
    MessageTypes.File => RoomMediaKind.file,
    _ => null,
  };
}

/// Pages back through a room's history with /messages and keeps the image,
/// video, audio and file messages it finds, decrypting them in encrypted
/// rooms. The server can't tell what's inside an encrypted event, so those
/// rooms are read message by message.
///
/// Starts at the newest message, or, with [RoomMediaLoader.around], at one
/// message anywhere in the history, from where it can page both ways.
class RoomMediaLoader extends ChangeNotifier {
  final Room room;

  RoomMediaLoader(this.room) : _anchor = null, _newerDone = true;

  /// Starts with just the photo or video [event] and finds the ones sent
  /// before and after it.
  RoomMediaLoader.around(Event event) : room = event.room, _anchor = event {
    _items[RoomMediaKind.visual]!.add(event);
    _seen.add(event.eventId);
    // The server doesn't know a message that's still being sent.
    if (!event.status.isSent) _done = _newerDone = true;
  }

  final Event? _anchor;

  final _items = <RoomMediaKind, List<Event>>{
    for (final k in RoomMediaKind.values) k: [],
  };
  final _seen = <String>{};
  String? _from;
  bool _started = false;
  bool _done = false;
  bool _loading = false;
  bool _disposed = false;
  Object? _error;

  // The same for paging forward from [_anchor].
  String? _newerFrom;
  bool _newerDone = false;
  bool _loadingNewer = false;
  Object? _newerError;
  Future<void>? _context;

  /// Encrypted messages we had no keys for; they might be attachments.
  int undecryptable = 0;

  /// The oldest message looked at so far, shown while searching.
  DateTime? reachedBack;

  List<Event> items(RoomMediaKind kind) => _items[kind]!;
  bool get done => _done;
  bool get loading => _loading;
  Object? get error => _error;
  bool get newerDone => _newerDone;
  bool get loadingNewer => _loadingNewer;
  Object? get newerError => _newerError;

  /// Keeps paging back until [kind] has at least [count] items or the start
  /// of the room is reached.
  Future<void> ensure(RoomMediaKind kind, int count) async {
    if (_loading || _done) return;
    _loading = true;
    _error = null;
    _notify();
    try {
      await _openContext();
      while (!_disposed && !_done && items(kind).length < count) {
        await _page();
        _notify();
      }
    } catch (e, s) {
      Logs().w('Loading room media failed', e, s);
      _error = e;
    } finally {
      _loading = false;
      _notify();
    }
  }

  /// Keeps paging forward until [kind] has at least [count] more items in
  /// front than now, or the newest message is reached.
  Future<void> ensureNewer(RoomMediaKind kind, int count) async {
    if (_loadingNewer || _newerDone) return;
    _loadingNewer = true;
    _newerError = null;
    _notify();
    try {
      final list = items(kind);
      final first = list.firstOrNull;
      int added() => first == null ? list.length : list.indexOf(first);
      await _openContext();
      while (!_disposed && !_newerDone && added() < count) {
        await _pageNewer();
        _notify();
      }
    } catch (e, s) {
      Logs().w('Loading newer room media failed', e, s);
      _newerError = e;
    } finally {
      _loadingNewer = false;
      _notify();
    }
  }

  /// Forgets failed loads, so that callers who hold off after one try
  /// again.
  void clearErrors() => _error = _newerError = null;

  Future<void> retry(RoomMediaKind kind, int count) => ensure(kind, count);

  String get _filter => jsonEncode(<String, Object?>{
      'lazy_load_members': true,
      'types': [EventTypes.Message, if (room.encrypted) EventTypes.Encrypted],
      // Encrypted events carry no url outside the ciphertext.
      if (!room.encrypted) 'contains_url': true,
    });

  int get _pageSize => room.encrypted ? 100 : 50;

  /// Finds [_anchor]'s place in the history, once, with the messages right
  /// around it. Does nothing for a loader that starts at the newest.
  Future<void> _openContext() async {
    final anchor = _anchor;
    if (anchor == null) return;
    try {
      await (_context ??= _loadContext(anchor));
    } catch (_) {
      _context = null; // So a later call tries again.
      rethrow;
    }
  }

  Future<void> _loadContext(Event anchor) async {
    final resp = await room.client.getEventContext(
      room.id,
      anchor.eventId,
      limit: _pageSize,
      filter: _filter,
    );
    for (final raw in resp.eventsBefore ?? const <MatrixEvent>[]) {
      await _add(raw);
    }
    for (final raw in resp.eventsAfter ?? const <MatrixEvent>[]) {
      await _add(raw, newer: true);
    }
    _started = true;
    _from = resp.start;
    if (resp.start == null) _done = true;
    _newerFrom = resp.end;
    if (resp.end == null) _newerDone = true;
    _notify();
  }

  Future<void> _pageNewer() async {
    final resp = await room.client.getRoomEvents(
      room.id,
      Direction.f,
      from: _newerFrom,
      limit: _pageSize,
      filter: _filter,
    );
    for (final raw in resp.chunk) {
      await _add(raw, newer: true);
    }
    _newerFrom = resp.end;
    if (resp.end == null || resp.chunk.isEmpty) _newerDone = true;
  }

  Future<void> _page() async {
    final resp = await room.client.getRoomEvents(
      room.id,
      Direction.b,
      from: _started ? _from : null,
      limit: _pageSize,
      filter: _filter,
    );
    _started = true;
    for (final raw in resp.chunk) {
      await _add(raw);
    }
    _from = resp.end;
    if (resp.end == null || resp.chunk.isEmpty) _done = true;
  }

  /// Lists [raw] if it's an attachment, at the end, or in front when
  /// [newer].
  Future<void> _add(MatrixEvent raw, {bool newer = false}) async {
    if (!_seen.add(raw.eventId)) return;
    var event = Event.fromMatrixEvent(raw, room);
    if (event.type == EventTypes.Encrypted) {
      final enc = room.client.encryption;
      if (enc != null) event = await enc.decryptRoomEvent(event);
      if (event.type == EventTypes.Encrypted) {
        undecryptable++;
        return;
      }
    }
    if (!newer) reachedBack = event.originServerTs;
    final kind = _kindOf(event);
    if (kind == null) return;
    final list = _items[kind]!;
    newer ? list.insert(0, event) : list.add(event);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Every photo, video, audio clip and file sent in [room], newest first,
/// in three tabs. Tapping opens the viewer / player or saves the file.
class RoomMediaPage extends StatefulWidget {
  final Room room;

  /// Scrolls the chat to a message (after this page closes).
  final ValueChanged<String>? onJumpTo;

  const RoomMediaPage({required this.room, this.onJumpTo, super.key});

  @override
  State<RoomMediaPage> createState() => _RoomMediaPageState();
}

class _RoomMediaPageState extends State<RoomMediaPage> {
  late final RoomMediaLoader _loader = RoomMediaLoader(widget.room);

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  void _showInChat(Event e) {
    final jump = widget.onJumpTo;
    if (jump == null) return;
    // As a panel it stays open while the chat scrolls.
    if (!SidePanelScope.isPanel(context)) Navigator.of(context).pop();
    jump(e.eventId);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: c.chat,
        appBar: sidePanelAppBar(
          context,
          backgroundColor: c.chat,
          title: const Text('Media'),
          closeTooltip: 'Close media',
          bottom: TabBar(
            labelColor: c.text,
            unselectedLabelColor: c.muted,
            indicatorColor: c.accent,
            // Fits "Photos & videos" in the narrow side panel.
            labelPadding: const EdgeInsets.symmetric(horizontal: 8),
            tabs: const [
              Tab(text: 'Photos & videos'),
              Tab(text: 'Audio'),
              Tab(text: 'Files'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final kind in RoomMediaKind.values)
              _MediaTab(
                key: PageStorageKey(kind),
                loader: _loader,
                kind: kind,
                onShowInChat: widget.onJumpTo == null ? null : _showInChat,
              ),
          ],
        ),
      ),
    );
  }
}

class _MediaTab extends StatefulWidget {
  final RoomMediaLoader loader;
  final RoomMediaKind kind;
  final void Function(Event)? onShowInChat;

  const _MediaTab({
    required this.loader,
    required this.kind,
    required this.onShowInChat,
    super.key,
  });

  @override
  State<_MediaTab> createState() => _MediaTabState();
}

class _MediaTabState extends State<_MediaTab>
    with AutomaticKeepAliveClientMixin {
  static const _batch = 30;
  final _scroll = ScrollController();
  int _wanted = _batch;

  RoomMediaLoader get loader => widget.loader;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    loader.addListener(_changed);
    _scroll.addListener(_onScroll);
    // After the first frame, so a sibling tab's load can finish first.
    WidgetsBinding.instance.addPostFrameCallback((_) => _more());
  }

  @override
  void dispose() {
    loader.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    // Another tab's load just ended; continue ours if we still want more.
    if (!loader.loading &&
        loader.error == null &&
        loader.items(widget.kind).length < _wanted) {
      scheduleMicrotask(_more);
    }
  }

  void _onScroll() {
    final p = _scroll.position;
    if (p.pixels > p.maxScrollExtent - 600) {
      final have = loader.items(widget.kind).length;
      if (have >= _wanted) _wanted = have + _batch;
      _more();
    }
  }

  void _more() {
    if (!mounted) return;
    loader.ensure(widget.kind, _wanted);
  }

  /// Items grouped by month, newest first.
  List<(String, List<Event>)> _groups(List<Event> events) {
    final groups = <(String, List<Event>)>[];
    String? current;
    for (final e in events) {
      final label = _monthLabel(e.originServerTs);
      if (label != current) {
        groups.add((label, []));
        current = label;
      }
      groups.last.$2.add(e);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = DampColors.of(context);
    final events = loader.items(widget.kind);
    final footer = _Footer(
      loader: loader,
      empty: events.isEmpty,
      kind: widget.kind,
      onRetry: () => loader.retry(widget.kind, _wanted),
    );
    final slivers = <Widget>[];
    for (final (label, group) in _groups(events)) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              label,
              style: TextStyle(
                color: c.muted,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
      if (widget.kind == RoomMediaKind.visual) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 160,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: group.length,
              itemBuilder: (context, i) => _MediaTile(
                event: group[i],
                loader: loader,
                onShowInChat: widget.onShowInChat,
              ),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverList.separated(
            itemCount: group.length,
            separatorBuilder: (_, _) =>
                Divider(color: c.selected, height: 1, indent: 16),
            itemBuilder: (context, i) => widget.kind == RoomMediaKind.audio
                ? _AudioRow(event: group[i], onShowInChat: widget.onShowInChat)
                : _FileRow(event: group[i], onShowInChat: widget.onShowInChat),
          ),
        );
      }
    }
    slivers.add(SliverToBoxAdapter(child: footer));
    return CustomScrollView(controller: _scroll, slivers: slivers);
  }
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String _monthLabel(DateTime t) => '${_months[t.month - 1]} ${t.year}';

String _dateLabel(DateTime t) =>
    '${_months[t.month - 1].substring(0, 3)} ${t.day}, ${t.year}';

String _sender(Event e) => e.senderFromMemoryOrFallback.calcDisplayname();

/// Spinner while searching, the end-of-history note, or an error.
class _Footer extends StatelessWidget {
  final RoomMediaLoader loader;
  final bool empty;
  final RoomMediaKind kind;
  final VoidCallback onRetry;

  const _Footer({
    required this.loader,
    required this.empty,
    required this.kind,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final muted = TextStyle(color: c.muted, fontSize: 13);
    if (loader.error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text("Couldn't load more media.", style: muted),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (!loader.done) {
      final back = loader.reachedBack;
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.muted),
            ),
            if (back != null) ...[
              const SizedBox(height: 8),
              Text('Looking back to ${_dateLabel(back)}', style: muted),
            ],
          ],
        ),
      );
    }
    final what = switch (kind) {
      RoomMediaKind.visual => 'photos or videos',
      RoomMediaKind.audio => 'audio',
      RoomMediaKind.file => 'files',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(24, empty ? 64 : 24, 24, 24),
      child: Column(
        children: [
          if (empty)
            Text(
              'No $what in this room yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted),
            ),
          if (loader.undecryptable > 0) ...[
            const SizedBox(height: 8),
            Text(
              '${loader.undecryptable} encrypted '
              '${loader.undecryptable == 1 ? 'message' : 'messages'} '
              "couldn't be decrypted, so some media may be missing.",
              textAlign: TextAlign.center,
              style: muted,
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> _openSheet(
  BuildContext context,
  Event e,
  void Function(Event)? onShowInChat,
) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              e.mediaFileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text('${_sender(e)} · ${_dateLabel(e.originServerTs)}'),
          ),
          if (onShowInChat != null)
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('Show in chat'),
              onTap: () {
                Navigator.pop(sheet);
                onShowInChat(e);
              },
            ),
          ListTile(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Download'),
            onTap: () {
              Navigator.pop(sheet);
              saveAttachment(context, e);
            },
          ),
        ],
      ),
    ),
  );
}

/// A square thumbnail in the photos & videos grid.
class _MediaTile extends StatefulWidget {
  final Event event;
  final RoomMediaLoader loader;
  final void Function(Event)? onShowInChat;

  const _MediaTile({
    required this.event,
    required this.loader,
    required this.onShowInChat,
  });

  @override
  State<_MediaTile> createState() => _MediaTileState();
}

class _MediaTileState extends State<_MediaTile> {
  Future<MatrixFile>? _file;

  bool get _isVideo => widget.event.messageType == MessageTypes.Video;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final e = widget.event;
    if (_isVideo && !e.hasThumbnail) {
      _file = null;
      return;
    }
    _file = MediaCache.loadImage(e, thumbnail: e.hasThumbnail && !e.isGif);
  }

  void _open() => MediaPagerPage.open(context, widget.loader, widget.event);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final e = widget.event;
    final duration = e.mediaDuration;
    final file = _file;
    return Semantics(
      button: true,
      label: e.mediaFileName,
      child: Material(
        color: c.sidebar,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: _open,
          onLongPress: () => _openSheet(context, e, widget.onShowInChat),
          onSecondaryTap: () => _openSheet(context, e, widget.onShowInChat),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (file != null)
                FutureBuilder<MatrixFile>(
                  future: file,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return MediaErrorTile(
                        message: "Couldn't load",
                        onRetry: () => setState(_load),
                      );
                    }
                    final data = snap.data;
                    if (data == null) {
                      return Center(
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.muted,
                          ),
                        ),
                      );
                    }
                    return Image.memory(
                      data.bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      cacheWidth: 320,
                      errorBuilder: (_, _, _) =>
                          Icon(Icons.broken_image_outlined, color: c.muted),
                    );
                  },
                ),
              if (_isVideo)
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: Color(0x99000000),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              if (_isVideo && duration != null)
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: MediaBadge(formatDuration(duration)),
                ),
              if (e.isGif)
                const Positioned(left: 4, bottom: 4, child: MediaBadge('GIF')),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row in the Files tab: tap to download.
class _FileRow extends StatelessWidget {
  final Event event;
  final void Function(Event)? onShowInChat;

  const _FileRow({required this.event, required this.onShowInChat});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final size = event.mediaSize;
    return ListTile(
      leading: Icon(_fileIcon(event), color: c.accent, size: 30),
      title: Text(
        event.mediaFileName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        [
          if (size != null) formatBytes(size),
          _sender(event),
          _dateLabel(event.originServerTs),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.muted, fontSize: 12),
      ),
      trailing: IconButton(
        tooltip: 'More',
        icon: Icon(Icons.more_vert, color: c.muted),
        onPressed: () => _openSheet(context, event, onShowInChat),
      ),
      onTap: () => saveAttachment(context, event),
    );
  }
}

IconData _fileIcon(Event e) {
  final mime = e.attachmentMimetype.toLowerCase();
  final name = e.mediaFileName.toLowerCase();
  if (mime == 'application/pdf' || name.endsWith('.pdf')) {
    return Icons.picture_as_pdf_outlined;
  }
  if (mime.contains('zip') ||
      mime.contains('compressed') ||
      RegExp(r'\.(zip|7z|rar|tar|gz)$').hasMatch(name)) {
    return Icons.folder_zip_outlined;
  }
  if (mime.startsWith('text/')) return Icons.description_outlined;
  return Icons.insert_drive_file_outlined;
}

/// A row in the Audio tab: who sent it and when, above the inline player.
class _AudioRow extends StatelessWidget {
  final Event event;
  final void Function(Event)? onShowInChat;

  const _AudioRow({required this.event, required this.onShowInChat});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_sender(event)} · ${_dateLabel(event.originServerTs)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
              IconButton(
                tooltip: 'More',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.more_vert, color: c.muted, size: 20),
                onPressed: () => _openSheet(context, event, onShowInChat),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AudioMessage(event: event),
          ),
        ],
      ),
    );
  }
}
