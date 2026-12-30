import '../calls/call_banner.dart';
import '../calls/call_prejoin_page.dart';
import '../calls/rtc_membership.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/markdown_editing.dart';
import '../formatting/send_formatted.dart';
import '../media/attachment_sender.dart';
import '../media/file_drop.dart';
import '../media/gif_picker.dart';
import '../media/pending_attachments.dart';
import '../media/room_media_page.dart';
import '../lists/lists_page.dart';
import '../lists/room_lists.dart';
import '../messages/discard_draft.dart';
import '../messages/drafts.dart';
import '../messages/jump_progress.dart';
import '../messages/mark_unread.dart';
import '../messages/message_editing.dart';
import '../messages/message_list.dart';
import '../messages/room_events.dart';
import '../settings/appearance_settings.dart';
import '../messages/message_row.dart';
import '../messages/user_sheet.dart';
import '../messages/pinned_messages.dart';
import '../messages/read_receipts.dart';
import '../messages/reply_bar.dart';
import '../messages/threads.dart';
import '../messages/typing.dart';
import '../messages/unread_divider.dart';
import '../notifications/notification_actions.dart';
import '../rooms/room_background.dart';
import '../rooms/room_settings_page.dart';
import '../settings/notification_settings.dart';
import '../settings/privacy_settings.dart';
import '../share/share_receiver.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/side_panel.dart';
import '../widgets/motion.dart';
import '../widgets/tap_dismisses_keyboard.dart';
import '../widgets/message_input.dart';
import '../widgets/hover_ink.dart';
import '../widgets/mxc_avatar.dart';
import '../home/invites.dart';
import '../rooms/invite_dialog.dart';
import '../moderation/report.dart';
import '../messages/polls.dart';
import '../rooms/room_upgrade.dart';

/// How far (in pixels) the user must scroll up from the newest message
/// before the "jump to latest" button shows.
const _jumpButtonThreshold = 300.0;

/// Asks a [RoomView] to scroll to a message. A new request each time, so
/// jumping to the same message twice works.
class JumpRequest {
  final String eventId;

  /// Set to open this thread (whose root is [eventId]) instead of
  /// scrolling, e.g. a thread row in the room list.
  final Event? threadRoot;

  JumpRequest(this.eventId) : threadRoot = null;

  JumpRequest.thread(Event root) : eventId = root.eventId, threadRoot = root;
}

/// The room panels that can open right of the chat on wide layouts.
enum RoomPanelKind { media, pins, threads, thread, lists }

/// A room panel for the home screen to show beside the chat.
class RoomPanel {
  final RoomPanelKind kind;
  final String roomId;

  /// The thread shown, for [RoomPanelKind.thread].
  final String? threadRootId;
  final Widget child;

  const RoomPanel({
    required this.kind,
    required this.roomId,
    required this.child,
    this.threadRootId,
  });
}

/// A room's header, timeline (newest at the bottom) and composer, sized to
/// sit inside the home layout. Messages in encrypted rooms are decrypted by
/// the SDK before they reach the timeline.
class RoomView extends StatefulWidget {
  final Room room;

  /// Shown before the room name, e.g. a button that opens the drawer.
  final Widget? leading;

  /// Whether the member list is showing, and how to toggle it. Null hides
  /// the button.
  final bool membersShown;
  final VoidCallback? onToggleMembers;

  /// Called after the user leaves or declines the room.
  final VoidCallback onLeft;

  /// Opens search with this room's filter filled in. Null hides it.
  final VoidCallback? onSearch;

  /// A message to scroll to, e.g. a search result.
  final JumpRequest? jumpTo;

  /// Opens another room, e.g. a direct chat started from someone's
  /// profile sheet.
  final ValueChanged<String>? onOpenRoom;

  /// Lets the home screen's keyboard shortcuts reach this room.
  final RoomShortcutTarget? keys;

  /// Shows media, pinned messages, threads or a thread beside the chat
  /// (wide layouts). Null opens them as full-screen pages.
  final ValueChanged<RoomPanel>? onShowPanel;

  /// The room panel showing beside the chat, to mark its header button.
  final RoomPanelKind? openPanel;

  /// Opened once the timeline loads: the same panel was open for the
  /// previous room, so it follows the user to this one.
  final RoomPanelKind? initialPanel;

  /// Opens room settings, e.g. beside the chat on wide layouts. Null
  /// opens them as a full-screen page.
  final VoidCallback? onOpenSettings;

  const RoomView({
    this.onOpenSettings,
    required this.room,
    this.keys,
    required this.onLeft,
    this.onOpenRoom,
    this.onSearch,
    this.jumpTo,
    this.leading,
    this.membersShown = false,
    this.onToggleMembers,
    this.onShowPanel,
    this.openPanel,
    this.initialPanel,
    super.key,
  });

  @override
  State<RoomView> createState() => _RoomViewState();
}

class _RoomViewState extends State<RoomView> with WidgetsBindingObserver {
  final _input = MarkdownEditingController();
  final _focus = FocusNode();

  /// Files attached to the message being written, shown above the
  /// composer until sent with it.
  late final _pending = PendingAttachments(
    uploadLimit: () async => (await room.client.getConfig()).mUploadSize,
  );
  final _scroll = ScrollController();
  final _jumper = MessageJumper();

  /// Tells open thread pages that the timeline changed.
  final _updates = _Updates();
  Timeline? _timeline;

  /// [_timeline] for thread panels beside the chat, which outlive a reload.
  final _liveTimeline = ValueNotifier<Timeline?>(null);
  bool _loadingHistory = false;
  bool _loadingFuture = false;

  /// True while scrolling to a message, so the scroll doesn't trigger
  /// loading newer messages.
  bool _jumping = false;

  /// Bumped by each jump and by cancelling one, so a superseded jump
  /// stops at its next step.
  int _jumpGen = 0;

  /// True while a jump fetches the message, shown as a pill over the chat.
  bool _jumpLoading = false;

  /// True while the newest messages are scrolled out of view.
  bool _showJumpToLatest = false;

  /// The message being replied to, shown above the composer.
  Event? _replyTo;

  /// The message being edited in the composer, if any.
  late final _edit = ComposerEdit(_input);

  /// Tinted for a moment after jumping to it.
  String? _highlighted;
  Timer? _highlightTimer;

  /// Whether the server has threads for this room (the timeline may not
  /// have loaded any of them yet).
  bool _serverHasThreads = false;

  /// Sends "typing" while the composer has text.
  late final _typing = TypingSender(room: room, controller: _input);

  /// Keeps what's in the composer when the room is left, and puts it back.
  late final _draft = ComposerDraft(room);

  /// Set once the saved draft is back, so the empty composer before that
  /// doesn't overwrite it.
  bool _draftRestored = false;

  /// The read marker (`m.fully_read`) as it was when the room opened, if
  /// it had unread messages. The room marks messages read while it's open,
  /// so this keeps the "New" line in place until the room is closed.
  String? _unreadMarker;

  /// The message "Mark as unread" made the first unread one: the "New"
  /// line goes right above it (instead of after [_unreadMarker]).
  String? _unreadFrom;

  /// Set after "Mark as unread" on a message here, so the room doesn't
  /// mark itself read again while it stays open.
  bool _keepUnread = false;

  /// The newest message we've sent a read receipt for.
  String? _lastRead;
  Timer? _readTimer;

  Room get room => widget.room;

  /// The room's shared lists.
  late final _lists = RoomLists.of(room);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _typing; // Start listening to the composer.
    _scroll.addListener(_maybeLoadHistory);
    _scroll.addListener(_updateJumpToLatest);
    _scroll.addListener(_maybeLoadFuture);
    AppearancePrefs.showRoomEvents.addListener(_roomEventsToggled);
    // A reaction alone (now the room list's latest event) isn't news.
    final newMessages =
        room.hasNewMessages && room.lastEvent?.type != EventTypes.Reaction;
    if (room.isUnread || newMessages) _unreadMarker = room.fullyRead;
    _unreadFrom = unreadFromEventId(room);
    if (room.membership != Membership.invite) _openTimeline();
    widget.keys?._attach(this);
    _restoreDraft();
    // On desktop and web, a newly opened room is ready to type in.
    if (!touchFirst && room.membership == Membership.join) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent != false) {
          _focus.requestFocus();
        }
      });
    }
  }

  /// "Mark as unread" on [event]: it becomes the first unread message, the
  /// "New" line moves above it and the room stays unread until it's
  /// opened again (or Escape marks it read).
  Future<void> _markUnreadFrom(Event event) async {
    final t = _timeline;
    if (t == null) return;
    _readTimer?.cancel();
    setState(() {
      _unreadFrom = event.eventId;
      _keepUnread = true;
    });
    try {
      await markUnreadFrom(room, event, t);
    } catch (e) {
      Logs().w('Could not mark as unread', e);
      if (!mounted) return;
      setState(() {
        _unreadFrom = null;
        _keepUnread = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't mark as unread: $e")));
    }
  }

  /// Escape with nothing to cancel: mark the room read, jump to the
  /// newest message and drop the "New" line.
  void _escapeKey() {
    if (_showJumpToLatest || _isFragment) _jumpToLatest();
    setState(() {
      _unreadMarker = null;
      _unreadFrom = null;
      _keepUnread = false;
    });
    markRoomRead(
      room.client,
      room.id,
      null,
    ).catchError((Object e) => Logs().v('Could not mark read', e));
  }

  /// A character typed while nothing has focus goes into the composer.
  bool _typeKey(String text) {
    if (room.membership != Membership.join) return false;
    final value = _input.value;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    _input.value = TextEditingValue(
      text: value.text.replaceRange(sel.start, sel.end, text),
      selection: TextSelection.collapsed(offset: sel.start + text.length),
    );
    _focus.requestFocus();
    return true;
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
    // After the draft, so shared files add to its files rather than
    // replacing them.
    _takeShare();
    ShareDelivery.changes.addListener(_takeShare);
  }

  /// Files or text shared from another app to this room ("Share to…"): the
  /// files go above the composer and the text into it, ready to send.
  void _takeShare() {
    if (!mounted || !_draftRestored) return;
    final shared = ShareDelivery.takeFor(room.id);
    if (shared == null) return;
    if (shared.files.isNotEmpty) _pending.add(shared.files);
    final text = shared.text.trim();
    if (text.isNotEmpty) {
      final old = _input.text.trimRight();
      final joined = old.isEmpty ? text : '$old\n$text';
      _typing.expectText(joined);
      _input.value = TextEditingValue(
        text: joined,
        selection: TextSelection.collapsed(offset: joined.length),
      );
    }
    _focus.requestFocus();
  }

  /// Remembers the composer's text, reply and files for this room.
  void _saveDraft() {
    if (!_draftRestored) return;
    _draft.save(
      text: _edit.draftText,
      replyTo: _edit.active ? null : _replyTo,
      files: [for (final f in _pending.items) f.source],
    );
  }

  @override
  void didUpdateWidget(RoomView old) {
    super.didUpdateWidget(old);
    final jump = widget.jumpTo;
    if (jump != null && !identical(jump, old.jumpTo) && _timeline != null) {
      _handleJump(jump);
    }
  }

  Future<void> _openTimeline() async {
    _checkThreads();
    // For the header's Lists button, and so they open at once.
    unawaited(_lists.load());
    await _loadTimeline();
    if (!mounted) return;
    switch (widget.initialPanel) {
      case RoomPanelKind.media:
        _openMedia();
      case RoomPanelKind.pins:
        if (room.pinnedEventIds.isNotEmpty) _openPinned();
      case RoomPanelKind.threads:
        _openThreads();
      case RoomPanelKind.lists:
        _openLists();
      case RoomPanelKind.thread || null:
        break;
    }
    final jump = widget.jumpTo;
    if (jump != null && mounted) _handleJump(jump);
  }

  void _handleJump(JumpRequest jump) {
    final root = jump.threadRoot;
    if (root == null) {
      _jumpTo(jump.eventId);
      return;
    }
    // The timeline's copy stays in step with edits and reactions.
    final loaded = _timeline?.events
        .where((e) => e.eventId == root.eventId)
        .firstOrNull;
    _openThread(loaded ?? root);
  }

  /// Loads the live timeline, or with [around] the messages around that
  /// event (a fragment, which fills in newer messages as you scroll down).
  /// [wanted] is checked once it loads: false drops it (a cancelled jump).
  Future<void> _loadTimeline({String? around, bool Function()? wanted}) async {
    final t = await room.getTimeline(
      onUpdate: _refresh,
      onChange: (_) => _refresh(),
      eventContextId: around,
    );
    if (!mounted || (wanted != null && !wanted())) {
      return t.cancelSubscriptions();
    }
    _timeline?.cancelSubscriptions();
    setState(() => _timeline = t);
    _liveTimeline.value = t;
    _markRead();
    // Fetch missing keys from the backup, or ask our other sessions.
    t.requestKeys(onlineKeyBackupOnly: false);
  }

  /// Whether the timeline is a fragment that stops short of the newest
  /// messages (after jumping to an old one).
  bool get _isFragment => _timeline?.canRequestFuture ?? false;

  Future<void> _checkThreads() async {
    try {
      final resp = await room.client.getThreadRoots(room.id, limit: 1);
      if (mounted && resp.chunk.isNotEmpty) {
        setState(() => _serverHasThreads = true);
      }
    } catch (e) {
      Logs().v('Could not check for threads', e);
    }
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    _updates.changed();
    _scheduleMarkRead();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleMarkRead();
    } else {
      _typing.stop();
      _saveDraft();
      _draft.store.flush();
    }
  }

  /// New messages count as read while the room is on screen, the app is
  /// in front and the newest message is in view. Batched, so a burst of
  /// messages sends one receipt.
  void _scheduleMarkRead() {
    _readTimer?.cancel();
    _readTimer = Timer(const Duration(milliseconds: 500), _markRead);
  }

  void _markRead() {
    final t = _timeline;
    if (t == null || !mounted || _showJumpToLatest || _isFragment) return;
    if (_keepUnread) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final newest = t.events.where((e) => e.status.isSynced).firstOrNull;
    if (newest == null || newest.eventId == _lastRead) return;
    _lastRead = newest.eventId;
    // Reading the room clears "Mark as unread" (room or message).
    if (room.markedUnread) {
      room.markUnread(false).catchError((Object e) {
        Logs().v('Could not clear the unread flag', e);
      });
    }
    clearUnreadFrom(room).catchError((Object e) {
      Logs().v('Could not clear the unread message', e);
    });
    t
        .setReadMarker(
          eventId: newest.eventId,
          public: PrivacyPrefs.of(room.client).readReceipts,
        )
        .catchError((Object e) {
          _lastRead = null;
          Logs().v('Could not send read receipt', e);
        });
  }

  @override
  void dispose() {
    widget.keys?._detach(this);
    ShareDelivery.changes.removeListener(_takeShare);
    _saveDraft();
    WidgetsBinding.instance.removeObserver(this);
    AppearancePrefs.showRoomEvents.removeListener(_roomEventsToggled);
    _readTimer?.cancel();
    _typing.dispose();
    _timeline?.cancelSubscriptions();
    _highlightTimer?.cancel();
    _updates.dispose();
    _liveTimeline.dispose();
    _scroll.dispose();
    _focus.dispose();
    _input.dispose();
    _pending.dispose();
    super.dispose();
  }

  /// The list is reversed, so "max extent" is the oldest message.
  void _maybeLoadHistory() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      _loadHistory();
    }
  }

  /// Near the bottom of a fragment: load the newer messages below.
  void _maybeLoadFuture() {
    if (_jumping || !_isFragment) return;
    if (_scroll.position.pixels <= 200) _loadFuture();
  }

  Future<void> _loadFuture() async {
    final t = _timeline;
    if (t == null || _loadingFuture || !t.canRequestFuture) return;
    _loadingFuture = true;
    try {
      final before = _scroll.position.maxScrollExtent;
      await t.requestFuture();
      t.requestKeys(onlineKeyBackupOnly: false);
      await WidgetsBinding.instance.endOfFrame;
      // The list is reversed, so newer messages grow it from the bottom.
      // Shift by what was added so the messages on screen stay put.
      if (mounted && _scroll.hasClients) {
        final grown = _scroll.position.maxScrollExtent - before;
        if (grown > 0) _scroll.jumpTo(_scroll.position.pixels + grown);
      }
    } catch (e) {
      Logs().w('Could not load newer messages', e);
    } finally {
      _loadingFuture = false;
    }
  }

  /// The list is reversed, so offset 0 is the newest message.
  void _updateJumpToLatest() {
    final show = _scroll.position.pixels > _jumpButtonThreshold;
    if (show != _showJumpToLatest) {
      setState(() => _showJumpToLatest = show);
      // Back at the newest messages: they're read now.
      if (!show) _scheduleMarkRead();
    }
  }

  /// Scrolls to the newest message. From far up, jumps most of the way
  /// first so the animation stays short.
  Future<void> _jumpToLatest() async {
    if (_isFragment) {
      // Swap the fragment for the live timeline, which ends at the newest.
      await _loadTimeline();
      await WidgetsBinding.instance.endOfFrame;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    if (!_scroll.hasClients) return;
    final viewport = _scroll.position.viewportDimension;
    if (_scroll.position.pixels > viewport * 2) _scroll.jumpTo(viewport);
    await _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _loadHistory() async {
    final t = _timeline;
    if (t == null || _loadingHistory || !t.canRequestHistory) return;
    _loadingHistory = true;
    try {
      await t.requestHistory();
      t.requestKeys(onlineKeyBackupOnly: false);
    } finally {
      _loadingHistory = false;
    }
  }

  /// Scrolls to [eventId] and tints it for a moment. Recent messages are
  /// found by loading a little more history; older ones load the messages
  /// around them (`/context`) in place of the live timeline. Thread
  /// replies open their thread instead.
  ///
  /// While it fetches, a "Loading message…" pill shows over the chat with
  /// a cancel button; a newer jump replaces an older one.
  Future<void> _jumpTo(String eventId) async {
    final gen = ++_jumpGen;
    _jumping = true;
    setState(() => _jumpLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _jumpToInner(eventId, () => mounted && gen == _jumpGen);
    } catch (e, s) {
      Logs().w('Could not jump to $eventId', e, s);
      if (mounted && gen == _jumpGen) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              "Couldn't load that message. Check your connection and "
              'try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted && gen == _jumpGen) {
        _jumping = false;
        setState(() => _jumpLoading = false);
      }
    }
  }

  /// Stops the jump in progress; the chat stays where it is.
  void _cancelJump() {
    _jumpGen++;
    _jumping = false;
    setState(() => _jumpLoading = false);
  }

  Future<void> _jumpToInner(String eventId, bool Function() current) async {
    final t = _timeline;
    if (t == null) return;
    final messenger = ScaffoldMessenger.of(context);
    void tell(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    bool loaded() =>
        _timeline != null &&
        _shownEvents(_timeline!).any((e) => e.eventId == eventId);
    // Already on screen or in memory: no fetch needed.
    final event = await t.getEventById(eventId);
    if (!current()) return;
    if (event == null) {
      tell(
        "That message couldn't be found. It may have been deleted, or "
        "it's from before you could see this room's history.",
      );
      return;
    }
    if (event.relationshipType == RelationshipTypes.thread) {
      final rootId = event.relationshipEventId;
      final root = rootId == null ? null : await t.getEventById(rootId);
      if (!current()) return;
      if (root != null) {
        _openThread(root);
      } else {
        tell("Couldn't open the thread that message is in.");
      }
      return;
    }
    for (var i = 0; i < 3 && !loaded() && t.canRequestHistory; i++) {
      await t.requestHistory();
      if (!current()) return;
    }
    if (!loaded()) await _loadTimeline(around: eventId, wanted: current);
    if (!current()) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!current()) return;
    if (!loaded() || !await _jumper.scrollTo(_scroll, eventId)) {
      if (current()) tell("Couldn't find that message in the timeline.");
      return;
    }
    if (!current()) return;
    _highlightTimer?.cancel();
    setState(() => _highlighted = eventId);
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlighted = null);
    });
  }

  void _openThread(Event root) {
    final t = _timeline;
    if (t == null) return;
    setState(() => _serverHasThreads = true);
    final show = widget.onShowPanel;
    if (show != null) {
      show(
        RoomPanel(
          kind: RoomPanelKind.thread,
          roomId: room.id,
          threadRootId: root.eventId,
          child: ValueListenableBuilder<Timeline?>(
            valueListenable: _liveTimeline,
            builder: (context, timeline, _) => ThreadPage(
              key: ValueKey(root.eventId),
              room: room,
              root: root,
              timeline: timeline ?? t,
              updates: _updates,
              onOpenRoom: widget.onOpenRoom,
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ThreadPage(
          room: room,
          root: root,
          timeline: t,
          updates: _updates,
          onOpenRoom: widget.onOpenRoom,
        ),
      ),
    );
  }

  /// Opens [page] beside the chat when the home screen allows it, or as a
  /// full-screen page.
  void _openPage(RoomPanelKind kind, Widget Function() page) {
    final show = widget.onShowPanel;
    if (show != null) {
      show(RoomPanel(kind: kind, roomId: room.id, child: page()));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page()));
  }

  void _openThreads() {
    final t = _timeline;
    if (t == null) return;
    _openPage(
      RoomPanelKind.threads,
      () => ValueListenableBuilder<Timeline?>(
        valueListenable: _liveTimeline,
        builder: (context, timeline, _) => ThreadsPage(
          room: room,
          timeline: timeline ?? t,
          updates: _updates,
          onOpenThread: _openThread,
        ),
      ),
    );
  }

  void _openMedia() => _openPage(
    RoomPanelKind.media,
    () => RoomMediaPage(room: room, onJumpTo: _jumpTo),
  );

  void _openLists() {
    final beside = widget.onShowPanel != null;
    _openPage(
      RoomPanelKind.lists,
      // Beside the chat, a list opens inside the panel.
      () => beside
          ? SidePanelNavigator(page: (_) => ListsPage(room: room))
          : ListsPage(room: room),
    );
  }

  /// "List" in the composer's + menu: names a new list and opens it.
  Future<void> _newList() async {
    final name = await askListName(
      context,
      title: 'New list',
      action: 'Create',
    );
    if (name == null || !mounted) return;
    final id = _lists.createList(name);
    if (widget.onShowPanel == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ListPage(room: room, listId: id, isNew: true),
        ),
      );
      return;
    }
    _lists.toOpen.value = id;
    // Opening it again would close it.
    if (widget.openPanel != RoomPanelKind.lists) _openLists();
  }

  void _openPinned() => _openPage(
    RoomPanelKind.pins,
    () => PinnedMessagesPage(room: room, onJumpTo: _jumpTo),
  );

  void _reply(Event event) {
    setState(() {
      if (_edit.active) _edit.end();
      _replyTo = event;
    });
    _saveDraft();
    _focus.requestFocus();
  }

  void _startEdit(Event event) {
    final timeline = _timeline;
    if (timeline == null) return;
    setState(() {
      _replyTo = null;
      _edit.start(event, timeline);
    });
    _focus.requestFocus();
  }

  void _cancelEdit() => setState(_edit.end);

  void _cancelReply() {
    setState(() => _replyTo = null);
    _saveDraft();
  }

  void _mention(User user) {
    insertMention(_input, user);
    _focus.requestFocus();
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
    // Trim blank lines, but keep the first line's indentation (code).
    final text = _input.text.trimRight().replaceFirst(RegExp(r'^(\s*\n)+'), '');
    final timeline = _timeline;
    if (_edit.active && timeline != null) {
      if (_edit.save(text, timeline)) setState(() {});
      return;
    }
    if (_pending.cantSendReason case final why?) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(why)));
      return;
    }
    // Sending counts as reading the room, as in most chat apps.
    _keepUnread = false;
    if (_pending.isNotEmpty) {
      // Files go first-file-captioned with the text, like one message
      // with attachments.
      sendAttachments(
        ScaffoldMessenger.of(context),
        room,
        _pending.take(),
        target: MessageTarget(replyTo: _replyTo),
        caption: text,
      );
      _input.clear();
      if (_replyTo != null) setState(() => _replyTo = null);
      if (_showJumpToLatest || _isFragment) _jumpToLatest();
      return;
    }
    if (text.trim().isEmpty) return;
    sendMarkdownMessage(room, text, target: MessageTarget(replyTo: _replyTo));
    _input.clear();
    if (_replyTo != null) setState(() => _replyTo = null);
    // Show the user their own message, even if they had scrolled up.
    if (_showJumpToLatest || _isFragment) _jumpToLatest();
  }

  Future<void> _enableEncryption() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on encryption?'),
        content: const Text(
          'Once on, encryption can not be turned off for this room.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (ok == true) await room.enableEncryption();
  }

  Future<void> _leave() async {
    await room.leave();
    widget.onLeft();
  }

  /// Messages for the main timeline, newest first. Reactions, edits and
  /// thread replies show elsewhere (on the message, in its text, in the
  /// thread).
  ///
  /// With Settings › Appearance › Show room events on, room events (joins,
  /// renames, role changes…) are mixed in.
  List<Event> _shownEvents(Timeline timeline) {
    final roomEvents = AppearancePrefs.showRoomEvents.value;
    return timeline.events
        .where(
          (e) =>
              (timelineEventTypes.contains(e.type) && !e.redacted) ||
              (roomEvents && isShownRoomEvent(e)),
        )
        .where(
          (e) =>
              e.relationshipType != RelationshipTypes.edit &&
              e.relationshipType != RelationshipTypes.thread &&
              // Poll votes and ends refer to their poll.
              e.relationshipType != RelationshipTypes.reference,
        )
        .toList();
  }

  void _roomEventsToggled() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final timeline = _timeline;
    final events = timeline == null ? <Event>[] : _shownEvents(timeline);
    final receipts = timeline == null
        ? const <String, List<Receipt>>{}
        : readReceiptsByEvent(timeline, events);
    final unreadFrom = _unreadFrom;
    final firstUnread = timeline == null
        ? null
        : unreadFrom != null
        // Only once it's loaded (scrolling back loads it).
        ? (events.any((e) => e.eventId == unreadFrom) ? unreadFrom : null)
        : firstUnreadEventId(
            timeline,
            // The "New" line goes above a message, not a room event.
            events.where((e) => !roomEventTypes.contains(e.type)).toList(),
            _unreadMarker,
          );
    final hasThreads =
        _serverHasThreads ||
        (timeline?.events.any(
              (e) => e.relationshipType == RelationshipTypes.thread,
            ) ??
            false);
    final name = room.getLocalizedDisplayname();
    final scope = timeline == null
        ? null
        : MessageListScope(
            timeline: timeline,
            onReply: _reply,
            onOpenThread: _openThread,
            onJumpTo: _jumpTo,
            onMention: _mention,
            onOpenRoom: widget.onOpenRoom,
            onEdit: _startEdit,
            onMarkUnread: _markUnreadFrom,
          );
    final editing = _edit.event;

    final sendFiles = editing != null || room.membership != Membership.join
        ? null
        : _attachFiles;

    return ColoredBox(
      color: c.chat,
      child: FileDropTarget(
        onFiles: sendFiles,
        label: 'Send to $name',
        child: Column(
          children: [
            _RoomHeader(
              room: room,
              leading: widget.leading,
              membersShown: widget.membersShown,
              openPanel: widget.openPanel,
              onToggleMembers: widget.onToggleMembers,
              onEnableEncryption: _enableEncryption,
              onLeave: _leave,
              onSearch: widget.onSearch,
              onOpenMedia: room.membership == Membership.join
                  ? _openMedia
                  : null,
              onOpenThreads: hasThreads && timeline != null
                  ? _openThreads
                  : null,
              lists: room.membership == Membership.join ? _lists : null,
              onOpenLists: _openLists,
              onOpenPinned: room.pinnedEventIds.isNotEmpty ? _openPinned : null,
              onOpenSettings:
                  widget.onOpenSettings ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          RoomSettingsPage(room: room, onLeft: widget.onLeft),
                    ),
                  ),
            ),
            if (room.membership == Membership.join) CallBanner(room: room),
            Expanded(
              child: room.membership == Membership.invite
                  ? InviteCard(
                      room: room,
                      onAccepted: () {
                        if (!mounted) return;
                        setState(() {});
                        _openTimeline();
                      },
                      onDeclined: widget.onLeft,
                    )
                  : timeline == null || scope == null
                  ? const DelayedSpinner()
                  // Messages fade in once loaded instead of popping in.
                  : FadeSlideIn(
                      duration: const Duration(milliseconds: 140),
                      child: Stack(
                        children: [
                          // The room's own background (or the default),
                          // from account data: only this user sees it.
                          Positioned.fill(child: RoomBackground(room: room)),
                          MessageList(
                            events: events,
                            scope: scope,
                            controller: _scroll,
                            jumper: _jumper,
                            highlightedId: _highlighted,
                            firstUnreadId: firstUnread,
                            receipts: receipts,
                            top: Builder(
                              builder: (context) {
                                if (!timeline.canRequestHistory) {
                                  return _RoomStart(
                                    room: room,
                                    onOpenRoom: widget.onOpenRoom,
                                  );
                                }
                                // The spinner is on screen, so the user has
                                // reached the top (or the room is short).
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => _loadHistory(),
                                );
                                return const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                );
                              },
                            ),
                          ),
                          Positioned(
                            top: 12,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: JumpProgressPill(
                                visible: _jumpLoading,
                                onCancel: _cancelJump,
                              ),
                            ),
                          ),
                          Positioned(
                            right: 16,
                            bottom: 16,
                            child: _JumpToLatestButton(
                              visible: _showJumpToLatest || _isFragment,
                              onPressed: _jumpToLatest,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            if (room.membership != Membership.invite)
              SwipeDownDismissesKeyboard(child: TypingIndicator(room: room)),
            if (room.membership == Membership.join && room.isExtinct)
              ReplacedRoomBanner(room: room, onOpenRoom: widget.onOpenRoom)
            else if (room.membership != Membership.invite)
              MessageInput(
                controller: _input,
                focusNode: _focus,
                room: room,
                onSend: _send,
                hint: editing != null ? editHint(editing) : 'Message $name',
                editing: editing != null,
                onEditLast: () {
                  final last = lastEditable(events);
                  if (last != null) _startEdit(last);
                },
                header: editing != null && timeline != null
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
                onList: editing != null || !canEditLists(room)
                    ? null
                    : _newList,
                onPoll:
                    editing != null ||
                        !room.canSendEvent(PollEventContent.startType)
                    ? null
                    : () => showCreatePollDialog(context, room),
                onGif: editing != null
                    ? null
                    : (gif) async {
                        await sendGifLink(
                          context,
                          room,
                          gif,
                          target: MessageTarget(replyTo: _replyTo),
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
                        target: MessageTarget(replyTo: _replyTo),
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

/// The open room's keyboard actions, for shortcuts the home screen
/// catches while nothing in the room has focus.
class RoomShortcutTarget {
  _RoomViewState? _view;

  void _attach(_RoomViewState view) => _view = view;

  /// A room that was swapped out may be disposed after its replacement
  /// attached, so only clear if it's still ours.
  void _detach(_RoomViewState view) {
    if (_view == view) _view = null;
  }

  bool get attached => _view != null;

  /// Marks the room read and jumps to the newest message.
  void escape() => _view?._escapeKey();

  /// Types [text] into the composer and focuses it. False if the room
  /// can't take messages (an invite).
  bool type(String text) => _view?._typeKey(text) ?? false;
}

class _Updates extends ChangeNotifier {
  void changed() => notifyListeners();
}

/// Floating button over the timeline that scrolls back to the newest
/// message. Fades and scales in when [visible].
class _JumpToLatestButton extends StatelessWidget {
  final bool visible;
  final VoidCallback onPressed;

  const _JumpToLatestButton({required this.visible, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedScale(
        scale: visible ? 1 : 0.6,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: 'Jump to latest message',
            backgroundColor: c.accent,
            foregroundColor: c.onAccent,
            onPressed: onPressed,
            child: const Icon(Icons.keyboard_double_arrow_down),
          ),
        ),
      ),
    );
  }
}

class _RoomHeader extends StatelessWidget {
  final Room room;
  final Widget? leading;
  final bool membersShown;
  final RoomPanelKind? openPanel;
  final VoidCallback? onToggleMembers;
  final VoidCallback onEnableEncryption;
  final VoidCallback onLeave;
  final VoidCallback onOpenSettings;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenMedia;

  /// Null hides the button (no threads / nothing pinned).
  final VoidCallback? onOpenThreads;
  final VoidCallback? onOpenPinned;

  /// The room's shared lists: a button once there are any, and always a
  /// menu entry. Null hides both.
  final RoomLists? lists;
  final VoidCallback onOpenLists;

  const _RoomHeader({
    required this.lists,
    required this.onOpenLists,
    required this.onOpenSettings,
    required this.onOpenThreads,
    required this.onOpenPinned,
    required this.room,
    required this.leading,
    required this.membersShown,
    this.openPanel,
    required this.onToggleMembers,
    required this.onEnableEncryption,
    required this.onLeave,
    this.onSearch,
    this.onOpenMedia,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Material(
      color: c.chat,
      elevation: 1,
      shadowColor: c.divider,
      child: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              if (leading != null) leading! else const SizedBox(width: 12),
              // The avatar, name and icons share one Expanded so the
              // action buttons always sit at the right edge, however short
              // the name is. Tapping them opens room settings.
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Tooltip(
                    message: room.isSpace ? 'Space settings' : 'Room settings',
                    waitDuration: const Duration(milliseconds: 600),
                    child: HoverInk(
                      onTap: onOpenSettings,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MxcAvatar(
                              client: room.client,
                              mxc: room.avatar,
                              name: room.getLocalizedDisplayname(),
                              size: 28,
                              radius: room.isDirectChat ? null : 8,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                room.getLocalizedDisplayname(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.text,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: room.encrypted
                                  ? 'End-to-end encrypted'
                                  : 'Not encrypted',
                              child: Icon(
                                room.encrypted ? Icons.lock : Icons.lock_open,
                                size: 15,
                                color: room.encrypted ? c.accent : c.muted,
                              ),
                            ),
                            if (room.pushRuleState != PushRuleState.notify) ...[
                              const SizedBox(width: 6),
                              Tooltip(
                                message:
                                    'Notifications: '
                                    '${pushRuleStateLabel(room.pushRuleState)}',
                                child: Icon(
                                  pushRuleStateIcon(room.pushRuleState),
                                  size: 15,
                                  color: c.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (onOpenPinned != null)
                IconButton(
                  tooltip: 'Pinned messages',
                  icon: openPanel == RoomPanelKind.pins
                      ? Icon(Icons.push_pin, color: c.accent)
                      : Icon(Icons.push_pin_outlined, color: c.muted),
                  onPressed: onOpenPinned,
                ),
              if (onOpenThreads != null)
                IconButton(
                  tooltip: 'Threads',
                  icon:
                      openPanel == RoomPanelKind.threads ||
                          openPanel == RoomPanelKind.thread
                      ? Icon(Icons.forum, color: c.accent)
                      : Icon(Icons.forum_outlined, color: c.muted),
                  onPressed: onOpenThreads,
                ),
              if (lists != null)
                ListenableBuilder(
                  listenable: lists!,
                  builder: (context, _) => lists!.lists.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: 'Lists',
                          icon: Icon(
                            Icons.checklist,
                            color: openPanel == RoomPanelKind.lists
                                ? c.accent
                                : c.muted,
                          ),
                          onPressed: onOpenLists,
                        ),
                ),
              CallStateBuilder(
                room: room,
                builder: (context, callMembers, ownCall) =>
                    PopupMenuButton<void>(
                      icon: Icon(Icons.more_vert, color: c.muted),
                      tooltip: 'More options',
                      itemBuilder: (_) => [
                        if (room.membership == Membership.join &&
                            (ownCall != null || canJoinCalls(room)))
                          _menuItem(
                            context,
                            icon: callMembers.isNotEmpty || ownCall != null
                                ? Icons.videocam
                                : Icons.videocam_outlined,
                            iconColor: callMembers.isNotEmpty || ownCall != null
                                ? DampColors.of(context).success
                                : null,
                            label: ownCall != null
                                ? 'Return to call'
                                : callMembers.isNotEmpty
                                ? 'Join video call'
                                : 'Start video call',
                            onTap: () => openCall(context, room),
                          ),
                        if (onSearch != null)
                          _menuItem(
                            context,
                            icon: Icons.search,
                            label: 'Search this room',
                            onTap: onSearch!,
                          ),
                        if (onOpenMedia != null)
                          _menuItem(
                            context,
                            icon: Icons.photo_library_outlined,
                            label: openPanel == RoomPanelKind.media
                                ? 'Hide media'
                                : 'View media',
                            onTap: onOpenMedia!,
                          ),
                        if (lists != null)
                          _menuItem(
                            context,
                            icon: Icons.checklist,
                            label: openPanel == RoomPanelKind.lists
                                ? 'Hide lists'
                                : 'Lists',
                            onTap: onOpenLists,
                          ),
                        if (onToggleMembers != null)
                          _menuItem(
                            context,
                            icon: membersShown
                                ? Icons.people_alt
                                : Icons.people_alt_outlined,
                            label: membersShown ? 'Hide members' : 'Members',
                            onTap: onToggleMembers!,
                          ),
                        if (!room.encrypted &&
                            room.canChangeStateEvent(EventTypes.Encryption))
                          _menuItem(
                            context,
                            icon: Icons.lock_outline,
                            label: 'Turn on encryption',
                            onTap: onEnableEncryption,
                          ),
                        if (canInviteTo(room))
                          _menuItem(
                            context,
                            icon: Icons.person_add_alt_1_outlined,
                            label: 'Invite people',
                            onTap: () => showInviteDialog(context, room),
                          ),
                        const PopupMenuDivider(),
                        if (!room.isDirectChat)
                          _menuItem(
                            context,
                            icon: Icons.flag_outlined,
                            label: 'Report room',
                            danger: true,
                            onTap: () =>
                                showReportDialog(context, ReportRoom(room)),
                          ),
                        _menuItem(
                          context,
                          icon: Icons.logout,
                          label: 'Leave room',
                          danger: true,
                          onTap: onLeave,
                        ),
                      ],
                    ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

PopupMenuItem<void> _menuItem(
  BuildContext context, {
  required IconData icon,
  required String label,
  required VoidCallback onTap,
  Color? iconColor,
  bool danger = false,
}) {
  final c = DampColors.of(context);
  return PopupMenuItem(
    onTap: onTap,
    child: Row(
      children: [
        Icon(icon, size: 20, color: danger ? c.danger : iconColor ?? c.muted),
        const SizedBox(width: 12),
        Flexible(
          child: Text(label, style: danger ? TextStyle(color: c.danger) : null),
        ),
      ],
    ),
  );
}

/// Shown above the oldest message once there's no more history to load.
class _RoomStart extends StatelessWidget {
  final Room room;
  final ValueChanged<String>? onOpenRoom;

  const _RoomStart({required this.room, this.onOpenRoom});

  /// Opens the room this one was upgraded from, joining it if needed.
  Future<void> _openPredecessor(BuildContext context, String id) async {
    final open = onOpenRoom;
    if (open == null) return;
    final client = room.client;
    if (client.getRoomById(id)?.membership == Membership.join) return open(id);
    try {
      final creator = room.getState(EventTypes.RoomCreate)?.senderId.domain;
      final joined = await client.joinRoom(id, via: [?creator]);
      await client.waitForRoomInSync(joined, join: true);
      open(joined);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open the old room: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MxcAvatar(
            client: room.client,
            mxc: room.avatar,
            name: name,
            size: 64,
          ),
          const SizedBox(height: 12),
          Text(
            room.isDirectChat ? name : 'Welcome to $name',
            style: TextStyle(
              color: c.text,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            room.isDirectChat
                ? 'This is the beginning of your direct messages with $name.'
                : 'This is the start of $name.',
            style: TextStyle(color: c.muted),
          ),
          if (predecessorRoomId(room) case final old?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                icon: const Icon(Icons.history, size: 18),
                label: const Text(
                  'This room continues an older one. See older messages',
                ),
                onPressed: () => _openPredecessor(context, old),
              ),
            ),
        ],
      ),
    );
  }
}
