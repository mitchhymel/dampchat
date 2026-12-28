import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/markdown_editing.dart';
import '../formatting/send_formatted.dart';
import '../home/room_preview.dart';
import '../media/attachment_sender.dart';
import '../media/file_drop.dart';
import '../media/gif_picker.dart';
import '../media/pending_attachments.dart';
import '../settings/appearance_settings.dart';
import '../rooms/room_background.dart';
import '../rooms/member_colors.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/side_panel.dart';
import '../widgets/message_input.dart';
import '../widgets/mxc_avatar.dart';
import 'discard_draft.dart';
import 'drafts.dart';
import 'message_editing.dart';
import 'message_list.dart';
import 'message_row.dart';
import 'user_sheet.dart';
import 'message_text.dart';
import 'reply_bar.dart';
import 'typing.dart';
import '../widgets/hover_ink.dart';
import '../widgets/tap_dismisses_keyboard.dart';

/// What's known about a thread: the server's summary on the root
/// (`unsigned.m.relations.m.thread`) merged with replies this session has
/// seen since.
class ThreadInfo {
  final int count;

  /// The newest reply. May still be encrypted when only the server's
  /// summary has it.
  final Event? latest;
  final bool participated;

  /// [latest] as it reads now: its newest edit's content when it was
  /// edited and the edit has loaded.
  final Event? shown;

  const ThreadInfo(this.count, this.latest, this.participated, [this.shown]);
}

/// Replies to [root] the timeline has loaded, newest first.
List<Event> threadReplies(Event root, Timeline timeline) =>
    root
        .aggregatedEvents(timeline, RelationshipTypes.thread)
        .where((e) => !e.redacted)
        .toList()
      ..sort((a, b) => b.originServerTs.compareTo(a.originServerTs));

ThreadInfo threadInfo(Event root, Timeline? timeline) {
  final me = root.room.client.userID;
  final local = timeline == null
      ? const <Event>[]
      : threadReplies(root, timeline);
  final server = root.unsigned
      ?.tryGetMap<String, Object?>('m.relations')
      ?.tryGetMap<String, Object?>(RelationshipTypes.thread);
  final serverCount = server?.tryGet<int>('count') ?? 0;
  Event? latest = local.firstOrNull;
  final serverLatest = server?.tryGetMap<String, Object?>('latest_event');
  if (serverLatest != null) {
    try {
      var e = Event.fromJson(
        Map<String, dynamic>.from(serverLatest),
        root.room,
      );
      if (latest == null || e.originServerTs.isAfter(latest.originServerTs)) {
        if (e.type == EventTypes.Encrypted) {
          // Works when this session already has the key.
          e = root.room.client.encryption?.decryptRoomEventSync(e) ?? e;
        }
        latest = e;
      }
    } catch (_) {}
  }
  final participated =
      server?.tryGet<bool>('current_user_participated') == true ||
      local.any((e) => e.senderId == me);
  return ThreadInfo(
    local.length > serverCount ? local.length : serverCount,
    latest,
    participated,
    timeline != null && latest != null && local.contains(latest)
        ? latest.getDisplayEvent(timeline)
        : latest,
  );
}

String _replies(int n) => n == 1 ? '1 reply' : '$n replies';

/// Under a thread's root in the room timeline: how many replies there are
/// and the latest one. Tapping it opens the thread.
class ThreadSummary extends StatelessWidget {
  final Event root;
  final ThreadInfo info;
  final VoidCallback onTap;

  const ThreadSummary({
    required this.root,
    required this.info,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final latest = info.latest;
    final sender = latest?.senderFromMemoryOrFallback;
    final name = sender?.calcDisplayname();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Material(
        color: c.input.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          mouseCursor: clickCursor,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.forum_outlined, size: 16, color: c.accent),
                  const SizedBox(width: 6),
                  Text(
                    _replies(info.count),
                    style: TextStyle(
                      color: c.accent,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  if (latest != null && sender != null) ...[
                    const SizedBox(width: 10),
                    MxcAvatar(
                      client: root.room.client,
                      mxc: sender.avatarUrl,
                      name: name!,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$name ',
                              style: TextStyle(
                                color: c.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (latest.type != EventTypes.Encrypted)
                              TextSpan(
                                text: eventSnippet(info.shown ?? latest),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatRoomTimestamp(context, latest.originServerTs),
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Every thread in a room, most recently active first, from the server's
/// `/threads` endpoint plus threads this session saw start since.
class ThreadsPage extends StatefulWidget {
  final Room room;
  final Timeline timeline;

  /// Fires whenever the room's timeline changes.
  final Listenable updates;
  final void Function(Event root) onOpenThread;

  const ThreadsPage({
    required this.room,
    required this.timeline,
    required this.updates,
    required this.onOpenThread,
    super.key,
  });

  @override
  State<ThreadsPage> createState() => _ThreadsPageState();
}

class _ThreadsPageState extends State<ThreadsPage> {
  final _scroll = ScrollController();
  final _roots = <String, Event>{};
  String? _nextBatch;
  bool _loading = false;
  bool _done = false;
  bool _mineOnly = false;
  Object? _error;

  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_refresh);
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
        _loadMore();
      }
    });
    _loadMore();
  }

  @override
  void dispose() {
    widget.updates.removeListener(_refresh);
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    setState(() => _loading = true);
    try {
      final resp = await room.client.getThreadRoots(
        room.id,
        limit: 25,
        from: _nextBatch,
      );
      final roots = await Future.wait(
        resp.chunk.map((m) async {
          final event = Event.fromMatrixEvent(m, room);
          return await room.client.encryption?.decryptRoomEvent(event) ?? event;
        }),
      );
      if (!mounted) return;
      setState(() {
        for (final r in roots) {
          _roots.putIfAbsent(r.eventId, () => r);
        }
        _nextBatch = resp.nextBatch;
        _done = resp.nextBatch == null;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<(Event, ThreadInfo)> _threads() {
    final timeline = widget.timeline;
    final roots = <String, Event>{..._roots};
    // Threads started since the list loaded, or the server hasn't
    // returned yet, that the timeline already knows about.
    for (final e in timeline.events) {
      if (e.relationshipType == RelationshipTypes.thread) {
        final rootId = e.relationshipEventId;
        if (rootId == null || roots.containsKey(rootId)) continue;
        final root = timeline.events
            .where((r) => r.eventId == rootId)
            .firstOrNull;
        if (root != null) roots[rootId] = root;
      }
    }
    final list = [
      for (final root in roots.values)
        if (!root.redacted) (root, threadInfo(root, timeline)),
    ]..removeWhere((t) => t.$2.count == 0 || (_mineOnly && !t.$2.participated));
    DateTime activity((Event, ThreadInfo) t) =>
        t.$2.latest?.originServerTs ?? t.$1.originServerTs;
    list.sort((a, b) => activity(b).compareTo(activity(a)));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final threads = _threads();
    return Scaffold(
      backgroundColor: c.chat,
      appBar: sidePanelAppBar(
        context,
        backgroundColor: c.chat,
        closeTooltip: 'Close threads',
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Threads'),
            Text(
              room.getLocalizedDisplayname(),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('All threads')),
                  ButtonSegment(value: true, label: Text('My threads')),
                ],
                selected: {_mineOnly},
                onSelectionChanged: (s) => setState(() => _mineOnly = s.first),
              ),
            ),
          ),
          Expanded(
            child: threads.isEmpty && !_loading
                ? Center(
                    child: Text(
                      _error != null
                          ? "Couldn't load threads: $_error"
                          : _mineOnly
                          ? "You haven't taken part in any threads here."
                          : 'No threads in this room yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted),
                    ),
                  )
                : ListView.separated(
                    controller: _scroll,
                    itemCount: threads.length + (_loading ? 1 : 0),
                    separatorBuilder: (_, _) =>
                        Divider(color: c.selected, height: 1, indent: 72),
                    itemBuilder: (context, i) {
                      if (i == threads.length) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final (root, info) = threads[i];
                      return _ThreadTile(
                        root: root,
                        info: info,
                        onTap: () => widget.onOpenThread(root),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ThreadTile extends StatelessWidget {
  final Event root;
  final ThreadInfo info;
  final VoidCallback onTap;

  const _ThreadTile({
    required this.root,
    required this.info,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final sender = root.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    final latest = info.latest;
    final latestName = latest?.senderFromMemoryOrFallback.calcDisplayname();
    return HoverInk(
      borderRadius: BorderRadius.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MxcAvatar(
              client: root.room.client,
              mxc: sender.avatarUrl,
              name: name,
              size: 40,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: nameColor(
                              context,
                              root.room,
                              root.senderId,
                              name,
                            ),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRoomTimestamp(context, root.originServerTs),
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    eventSnippet(root),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.text, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: _replies(info.count),
                          style: TextStyle(
                            color: c.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (latest != null)
                          TextSpan(
                            text:
                                '  ·  Last reply from $latestName '
                                '${formatRoomTimestamp(context, latest.originServerTs)}',
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One thread: its root at the top, the replies under it (newest at the
/// bottom) and a composer that sends into the thread.
class ThreadPage extends StatefulWidget {
  final Room room;
  final Event root;
  final Timeline timeline;

  /// Fires whenever the room's timeline changes.
  final Listenable updates;

  /// Opens another room (a direct chat from someone's profile sheet).
  final ValueChanged<String>? onOpenRoom;

  const ThreadPage({
    required this.room,
    required this.root,
    required this.timeline,
    required this.updates,
    this.onOpenRoom,
    super.key,
  });

  @override
  State<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends State<ThreadPage> {
  final _input = MarkdownEditingController();
  final _focus = FocusNode();

  /// Files attached to the message being written, shown above the
  /// composer until sent with it.
  late final _pending = PendingAttachments(
    uploadLimit: () async => (await room.client.getConfig()).mUploadSize,
  );
  final _scroll = ScrollController();
  final _jumper = MessageJumper();
  Event? _replyTo;
  late final _edit = ComposerEdit(_input);
  String? _highlighted;
  Timer? _highlightTimer;
  bool _loading = true;
  late final _typing = TypingSender(room: room, controller: _input);

  /// Keeps what's in the composer when the thread is closed.
  late final _draft = ComposerDraft(room, threadRootId: widget.root.eventId);
  bool _draftRestored = false;

  Room get room => widget.room;
  Timeline get timeline => widget.timeline;

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_refresh);
    _typing; // Start listening to the composer.
    _restoreDraft();
    _load();
    // Opened to reply: start typing straight away.
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  Future<void> _restoreDraft() async {
    await _draft.restore(
      (draft) {
        if (!mounted) return;
        if (_input.text.isEmpty && draft.text.isNotEmpty) {
          _typing.expectText(draft.text);
          _input.value = TextEditingValue(
            text: draft.text,
            selection: TextSelection.collapsed(offset: draft.text.length),
          );
        }
        if (_pending.isEmpty) _pending.add(draft.files);
      },
      onReply: (event) {
        if (mounted && _replyTo == null && !_edit.active) {
          setState(() => _replyTo = event);
        }
      },
    );
    if (!mounted) return;
    _draftRestored = true;
    _input.addListener(_saveDraft);
    _pending.addListener(_saveDraft);
  }

  void _saveDraft() {
    if (!_draftRestored) return;
    _draft.save(
      text: _edit.draftText,
      replyTo: _edit.active ? null : _replyTo,
      files: [for (final f in _pending.items) f.source],
    );
  }

  void _cancelReply() {
    setState(() => _replyTo = null);
    _saveDraft();
  }

  Future<void> _load() async {
    try {
      await timeline.fetchAggregatedEvents(
        widget.root.eventId,
        RelationshipTypes.thread,
      );
    } catch (e, s) {
      Logs().w('Could not load thread', e, s);
    }
    if (!mounted) return;
    setState(() => _loading = false);
    // Reactions to replies older than the loaded timeline.
    final ids = [
      widget.root.eventId,
      for (final e in threadReplies(widget.root, timeline).take(40)) e.eventId,
    ];
    for (final id in ids) {
      if (!mounted) return;
      await timeline
          .fetchAggregatedEvents(id, RelationshipTypes.reaction)
          .catchError((_) {});
    }
  }

  @override
  void didUpdateWidget(ThreadPage old) {
    super.didUpdateWidget(old);
    if (!identical(old.updates, widget.updates)) {
      old.updates.removeListener(_refresh);
      widget.updates.addListener(_refresh);
    }
    // The room reloaded its timeline (e.g. jumped to an old message while
    // this thread stays open beside it): fetch the replies into the new one.
    if (!identical(old.timeline, widget.timeline)) _load();
  }

  @override
  void dispose() {
    widget.updates.removeListener(_refresh);
    _saveDraft();
    _typing.dispose();
    _highlightTimer?.cancel();
    _input.dispose();
    _pending.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Adds dropped, pasted or picked files to the message being written.
  Future<void> _attachFiles(List<AttachmentSource> files) async {
    if (files.isEmpty || !mounted) return;
    _pending.add(files);
    _focus.requestFocus();
  }

  Future<void> _pickFiles(AttachmentKind kind) async {
    final picked = await pickAttachments(context, kind);
    await _attachFiles(picked);
  }

  void _send() {
    final text = _input.text.trimRight().replaceFirst(RegExp(r'^(\s*\n)+'), '');
    if (_edit.active) {
      if (_edit.save(text, timeline)) setState(() {});
      return;
    }
    if (_pending.cantSendReason case final why?) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(why)));
      return;
    }
    if (_pending.isNotEmpty) {
      // Files go first-file-captioned with the text, like one message
      // with attachments.
      sendAttachments(
        ScaffoldMessenger.of(context),
        room,
        _pending.take(),
        target: _target(),
        caption: text,
      );
      _input.clear();
      setState(() => _replyTo = null);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    if (text.trim().isEmpty) return;
    sendMarkdownMessage(room, text, target: _target());
    _input.clear();
    setState(() => _replyTo = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _startEdit(Event event) {
    setState(() {
      _replyTo = null;
      _edit.start(event, timeline);
    });
    _focus.requestFocus();
  }

  void _cancelEdit() => setState(_edit.end);

  MessageTarget _target() => MessageTarget(
    replyTo: _replyTo,
    threadRootId: widget.root.eventId,
    threadLastEventId: threadReplies(
      widget.root,
      timeline,
    ).firstOrNull?.eventId,
  );

  Future<void> _jumpTo(String eventId) async {
    if (eventId == widget.root.eventId) {
      if (_scroll.hasClients) {
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } else if (!await _jumper.scrollTo(_scroll, eventId)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("That message isn't in this thread.")),
      );
      return;
    }
    _highlightTimer?.cancel();
    setState(() => _highlighted = eventId);
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlighted = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final replies = threadReplies(widget.root, timeline);
    final root =
        timeline.events
            .where((e) => e.eventId == widget.root.eventId)
            .firstOrNull ??
        widget.root;
    final scope = MessageListScope(
      timeline: timeline,
      onReply: (e) {
        setState(() {
          if (_edit.active) _edit.end();
          _replyTo = e;
        });
        _saveDraft();
        _focus.requestFocus();
      },
      onEdit: _startEdit,
      onOpenThread: null,
      onJumpTo: _jumpTo,
      onMention: (user) {
        insertMention(_input, user);
        _focus.requestFocus();
      },
      onOpenRoom: widget.onOpenRoom,
    );
    final count = threadInfo(root, timeline).count;
    final editing = _edit.event;
    final sendFiles = editing != null || !room.canSendDefaultMessages
        ? null
        : _attachFiles;

    return Scaffold(
      backgroundColor: c.chat,
      appBar: sidePanelAppBar(
        context,
        backgroundColor: c.chat,
        closeTooltip: 'Close thread',
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Thread'),
            Text(
              room.getLocalizedDisplayname(),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
        ),
      ),
      body: FileDropTarget(
        onFiles: sendFiles,
        label: 'Send to this thread',
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: RoomBackground(room: room)),
                  MessageList(
                    events: replies,
                    scope: scope,
                    controller: _scroll,
                    jumper: _jumper,
                    highlightedId: _highlighted,
                    topTime: root.originServerTs,
                    top: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        MessageRow(
                          event: root,
                          showHeader: true,
                          scope: scope,
                          highlighted: _highlighted == root.eventId,
                          card:
                              AppearancePrefs.messageListStyle.value ==
                              MessageListStyle.cards,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Row(
                            children: [
                              Text(
                                _loading && replies.isEmpty
                                    ? 'Loading replies…'
                                    : count == 0
                                    ? 'No replies yet'
                                    : _replies(count),
                                style: TextStyle(
                                  color: c.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Divider(color: c.selected, height: 1),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SwipeDownDismissesKeyboard(child: TypingIndicator(room: room)),
            if (room.canSendDefaultMessages)
              MessageInput(
                controller: _input,
                focusNode: _focus,
                room: room,
                onSend: _send,
                hint: editing != null ? editHint(editing) : 'Reply in thread',
                editing: editing != null,
                onEditLast: () {
                  final last = lastEditable([...replies, root]);
                  if (last != null) _startEdit(last);
                },
                header: editing != null
                    ? EditBar(
                        event: editing,
                        timeline: timeline,
                        onCancel: _cancelEdit,
                      )
                    : _replyTo == null
                    ? null
                    : ReplyBar(event: _replyTo!, onCancel: _cancelReply),
                onEscape: editing != null
                    ? _cancelEdit
                    : _replyTo == null
                    ? null
                    : _cancelReply,
                onAttach: editing != null ? null : _pickFiles,
                replying: _replyTo != null,
                onDiscardDraft: () => discardDraft(
                  context,
                  input: _input,
                  pending: _pending,
                  replyTo: _replyTo,
                  setReply: (reply) {
                    if (!mounted) return;
                    setState(() => _replyTo = reply);
                    _saveDraft();
                  },
                ),
                onGif: editing != null
                    ? null
                    : (gif) async {
                        await sendGifLink(
                          context,
                          room,
                          gif,
                          target: _target(),
                        );
                        if (_replyTo != null && mounted) _cancelReply();
                      },
                onImage: editing != null
                    ? null
                    : (bytes, name) => sendInsertedImage(
                        context,
                        room,
                        bytes,
                        name,
                        target: _target(),
                      ),
                onFiles: sendFiles,
                attachments: editing != null ? null : _pending,
              ),
          ],
        ),
      ),
    );
  }
}
