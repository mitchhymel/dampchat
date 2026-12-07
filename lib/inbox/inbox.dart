import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inbox_match.dart';

/// Events read from this device's store per room on startup.
const _localScanLimit = 1000;

/// Server notifications per page, and pages fetched on startup.
const _notificationPageSize = 50;
const _initialNotificationPages = 2;

/// History fetched (and decrypted) per room for "Look further back".
const _historyPageSize = 250;

/// Rooms or lookups run at once.
const _concurrency = 3;

/// Event ids marked read by hand that are remembered.
const _maxReadIds = 500;

/// A message in the inbox: someone mentioned the user, replied to them, or
/// posted in a thread they started.
class InboxItem {
  final Event event;
  final InboxReason reason;

  /// The newest edit of the message, if any.
  Event? edit;

  /// The server says the user has read it (`/notifications`).
  bool serverRead;

  InboxItem(this.event, this.reason, {this.serverRead = false});

  Room get room => event.room;
  String get eventId => event.eventId;
  DateTime get time => event.originServerTs;

  /// The thread it's in, if any.
  String? get threadRootId => event.relationshipType == RelationshipTypes.thread
      ? event.relationshipEventId
      : null;

  /// The message text as last edited.
  String? get editedBody => edit?.content
      .tryGetMap<String, Object?>('m.new_content')
      ?.tryGet<String>('body');
}

/// Collects the messages that @mention the user or reply to them, across
/// every joined room.
///
/// The server can't read encrypted messages, so it can't tell which
/// encrypted ones mention the user. So messages are checked here, on the
/// device, after decryption, from three places:
/// - what this device already stores for each room,
/// - the server's notification list (`GET /notifications`), decrypted here,
///   which reaches back further for rooms that notify,
/// - new messages as they arrive.
/// "Look further back" pages through each room's older history.
///
/// Read state: an item is read once the room's (or thread's) read receipt
/// is past it, the server says so, or the user marks it read here.
class Inbox extends ChangeNotifier {
  static final _byClient = Expando<Inbox>();

  /// The inbox for [client]'s signed-in user, started on first use.
  static Inbox of(Client client) {
    final existing = _byClient[client];
    if (existing != null && existing._userId == client.userID) return existing;
    // Signed out and in again, maybe as someone else.
    existing?.dispose();
    return _byClient[client] = Inbox._(client).._start();
  }

  final Client client;
  final String? _userId;

  Inbox._(this.client) : _userId = client.userID;

  final _items = <String, InboxItem>{};
  List<InboxItem>? _sorted;

  /// Edits seen before the message they change, by target id.
  final _pendingEdits = <String, Event>{};

  /// Senders of looked-up messages (replied-to messages, thread roots);
  /// null when it couldn't be found.
  final _senders = <String, Future<String?>>{};

  final _subs = <StreamSubscription<Object?>>[];
  bool _disposed = false;

  // ---- Read state ----

  final _readIds = <String>{};

  /// Marked unread by hand: stays unread whatever the receipts say.
  final _unreadIds = <String>{};

  /// Everything up to this time (ms) is read: "Mark all read".
  int _readBefore = 0;
  int _unread = -1;

  // ---- Loading state ----

  bool _scanning = false;
  String? _notificationsNext;
  bool _notificationsDone = false;
  bool _notificationsLoading = false;
  Object? error;

  /// Per room, where its older history continues ("Look further back"),
  /// null once it's all been read.
  final _historyNext = <String, String?>{};
  final _historyUntil = <String, DateTime?>{};
  int _historyRunning = 0;
  int historyDone = 0;
  int historyTotal = 0;

  String get _me => client.userID ?? '';

  /// Newest first.
  List<InboxItem> get items =>
      _sorted ??= _items.values.toList()
        ..sort((a, b) => b.time.compareTo(a.time));

  bool get loading => _scanning || _notificationsLoading || _historyRunning > 0;

  bool get historyLoading => _historyRunning > 0;

  /// Whether "Look further back" can find more.
  bool get canLoadMore =>
      !loading &&
      (!_notificationsDone || _joinedRooms.any(_roomHasMoreHistory));

  bool _roomHasMoreHistory(Room r) =>
      !_historyNext.containsKey(r.id) || _historyNext[r.id] != null;

  /// How far back every room has been looked through, once "Look further
  /// back" has run: the newest stopping point among rooms with more.
  DateTime? get searchedBackTo {
    DateTime? limit;
    for (final r in _joinedRooms) {
      if (!_historyNext.containsKey(r.id) || _historyNext[r.id] == null) {
        continue;
      }
      final t = _historyUntil[r.id];
      if (t != null && (limit == null || t.isAfter(limit))) limit = t;
    }
    return limit;
  }

  /// Unread items, for the badge.
  int get unreadCount => _unread < 0 ? _countUnread() : _unread;

  Iterable<Room> get _joinedRooms =>
      client.rooms.where((r) => !r.isSpace && r.membership == Membership.join);

  // ---- Start ----

  Future<void> _start() async {
    _subs
      ..add(client.onTimelineEvent.stream.listen(_onEvent))
      ..add(client.onDecryptedTimelineEvent.stream.listen(_onEvent))
      ..add(client.onHistoryEvent.stream.listen(_onEvent))
      // Read receipts move with syncs.
      ..add(client.onSync.stream.listen((_) => _recount()));
    await _loadReadState();
    _scanning = true;
    _notify();
    try {
      if (client.rooms.isEmpty && client.prevBatch == null) {
        // Not synced yet: wait for the rooms to arrive.
        await client.onSync.stream.first
            .timeout(const Duration(seconds: 60))
            .catchError((Object _) => SyncUpdate(nextBatch: ''));
      }
      await _scanLocal();
    } catch (e, s) {
      Logs().w('Inbox: could not read stored messages', e, s);
    } finally {
      _scanning = false;
      _notify();
    }
    for (var i = 0; i < _initialNotificationPages && !_notificationsDone; i++) {
      await _loadNotifications();
    }
  }

  /// Checks what this device has stored for every joined room.
  Future<void> _scanLocal() async {
    final queue = _joinedRooms.toList();
    Future<void> worker() async {
      while (queue.isNotEmpty && !_disposed) {
        final room = queue.removeLast();
        try {
          final events = await client.database.getEventList(
            room,
            limit: _localScanLimit,
          );
          for (final e in events) {
            await _consider(e);
          }
        } catch (e, s) {
          Logs().w('Inbox: could not scan ${room.id}', e, s);
        }
      }
    }

    await Future.wait([for (var i = 0; i < _concurrency; i++) worker()]);
  }

  /// One page of the server's notification list, decrypted here.
  Future<void> _loadNotifications() async {
    if (_notificationsDone || _notificationsLoading || _disposed) return;
    _notificationsLoading = true;
    _notify();
    try {
      final resp = await client.getNotifications(
        from: _notificationsNext,
        limit: _notificationPageSize,
      );
      for (final n in resp.notifications) {
        final room = client.getRoomById(n.roomId);
        if (room == null || room.membership != Membership.join) continue;
        var event = Event.fromMatrixEvent(n.event, room);
        if (event.type == EventTypes.Encrypted) {
          event = await _decrypt(event);
        }
        await _consider(event, serverRead: n.read);
      }
      _notificationsNext = resp.nextToken;
      _notificationsDone = resp.nextToken == null || resp.notifications.isEmpty;
    } catch (e, s) {
      Logs().w('Inbox: could not load notifications', e, s);
      error = e;
      _notificationsDone = true;
    } finally {
      _notificationsLoading = false;
      _notify();
    }
  }

  Future<Event> _decrypt(Event event) async {
    final encryption = client.encryption;
    if (encryption == null) return event;
    try {
      return await encryption.decryptRoomEvent(event, store: false);
    } catch (_) {
      return event;
    }
  }

  /// "Look further back": the next page of notifications, and a page of
  /// older history in every room that has more.
  Future<void> loadMore() async {
    if (loading) return;
    final rooms = _joinedRooms.where(_roomHasMoreHistory).toList();
    historyDone = 0;
    historyTotal = rooms.length;
    _historyRunning++;
    _notify();
    final queue = [...rooms];
    Future<void> worker() async {
      while (queue.isNotEmpty && !_disposed) {
        final room = queue.removeAt(0);
        await _loadHistory(room);
        historyDone++;
        _notify();
      }
    }

    try {
      await Future.wait([
        _loadNotifications(),
        for (var i = 0; i < _concurrency; i++) worker(),
      ]);
    } finally {
      _historyRunning--;
      _notify();
    }
  }

  Future<void> _loadHistory(Room room) async {
    try {
      final result = await room.searchEvents(
        searchFunc: (e) =>
            e.senderId != _me && inboxCandidate(e.content, _me) != null,
        nextBatch: _historyNext[room.id],
        limit: _historyPageSize,
      );
      _historyNext[room.id] = result.nextBatch;
      _historyUntil[room.id] = result.searchedUntil;
      for (final e in result.events) {
        await _consider(e);
      }
    } catch (e, s) {
      Logs().w('Inbox: could not read history of ${room.id}', e, s);
      _historyNext[room.id] = null;
    }
  }

  // ---- Classifying ----

  void _onEvent(Event event) {
    if (event.type == EventTypes.Redaction) {
      final redacts = event.redacts;
      if (redacts != null && _items.remove(redacts) != null) _changed();
      return;
    }
    _consider(event);
  }

  Future<void> _consider(Event event, {bool serverRead = false}) async {
    if (_disposed || event.senderId == _me || event.redacted) return;
    if (event.type != EventTypes.Message && event.type != EventTypes.Sticker) {
      return;
    }
    final existing = _items[event.eventId];
    if (existing != null) {
      if (serverRead && !existing.serverRead) {
        existing.serverRead = true;
        _recount();
      }
      return;
    }
    if (event.relationshipType == RelationshipTypes.edit) {
      _noteEdit(event);
      return;
    }
    final candidate = inboxCandidate(event.content, _me);
    if (candidate == null) return;

    String? replyToSender;
    final replyTo = candidate.replyToId;
    if (replyTo != null) {
      // Clients that send m.mentions also mention the replied-to sender,
      // so a reply whose m.mentions leaves the user out is to someone
      // else: no need to ask the server.
      final askServer = candidate.mentionsMe || !candidate.hasMentionsField;
      replyToSender = await _senderOf(event.room, replyTo, askServer);
    }
    String? rootSender;
    final root = candidate.threadRootId;
    if (root != null && replyToSender != _me && !candidate.mentionsMe) {
      rootSender = await _senderOf(event.room, root, true);
    }
    final reason = inboxReason(
      candidate,
      me: _me,
      replyToSender: replyToSender,
      threadRootSender: rootSender,
    );
    if (reason == null || _disposed || _items.containsKey(event.eventId)) {
      return;
    }
    final item = InboxItem(event, reason, serverRead: serverRead);
    item.edit = _pendingEdits.remove(event.eventId);
    _items[event.eventId] = item;
    _changed();
  }

  void _noteEdit(Event edit) {
    final target = edit.relationshipEventId;
    if (target == null) return;
    final item = _items[target];
    final current = item?.edit ?? _pendingEdits[target];
    if (current != null &&
        !edit.originServerTs.isAfter(current.originServerTs)) {
      return;
    }
    if (item == null) {
      if (_pendingEdits.length < 2000) _pendingEdits[target] = edit;
      return;
    }
    item.edit = edit;
    _changed();
  }

  /// Who sent [eventId]: from this device's store, else (when [askServer])
  /// from the server.
  Future<String?> _senderOf(Room room, String eventId, bool askServer) {
    final cached = _senders[eventId];
    if (cached != null) return cached;
    final lookup = _lookUpSender(room, eventId, askServer);
    _senders[eventId] = lookup;
    // A miss from the store alone may be found on the server later.
    if (!askServer) {
      lookup.then((s) {
        if (s == null) _senders.remove(eventId);
      });
    }
    return lookup;
  }

  Future<String?> _lookUpSender(
    Room room,
    String eventId,
    bool askServer,
  ) async {
    try {
      final stored = await client.database.getEventById(eventId, room);
      if (stored != null) return stored.senderId;
      if (!askServer) return null;
      final raw = await _serverLookups.run(
        () => client.getOneRoomEvent(room.id, eventId),
      );
      return raw.senderId;
    } catch (_) {
      return null;
    }
  }

  final _serverLookups = _Limiter(_concurrency);

  // ---- Read state ----

  String get _readIdsKey => 'inbox.read.$_me';
  String get _readBeforeKey => 'inbox.readBefore.$_me';
  String get _unreadIdsKey => 'inbox.unread.$_me';

  Future<void> _loadReadState() async {
    try {
      final store = SharedPreferencesAsync();
      _readIds.addAll(await store.getStringList(_readIdsKey) ?? const []);
      _readBefore = await store.getInt(_readBeforeKey) ?? 0;
      _unreadIds.addAll(await store.getStringList(_unreadIdsKey) ?? const []);
    } catch (e) {
      Logs().w('Inbox: could not load read state', e);
    }
  }

  void _saveReadState() {
    final store = SharedPreferencesAsync();
    final ids = _readIds.toList();
    if (ids.length > _maxReadIds) {
      _readIds
        ..clear()
        ..addAll(ids.sublist(ids.length - _maxReadIds));
    }
    Future.wait([
      store.setStringList(_readIdsKey, _readIds.toList()),
      store.setInt(_readBeforeKey, _readBefore),
      store.setStringList(_unreadIdsKey, _unreadIds.toList()),
    ]).catchError((Object e) {
      Logs().w('Inbox: could not save read state', e);
      return <void>[];
    });
  }

  bool isRead(InboxItem item) {
    if (_unreadIds.contains(item.eventId)) return false;
    if (item.serverRead || _readIds.contains(item.eventId)) return true;
    final ts = item.time.millisecondsSinceEpoch;
    if (ts <= _readBefore) return true;
    // The SDK's own test for an unread room: the receipt's time against
    // the message's.
    final state = item.room.receiptState;
    bool covers(LatestReceiptStateForTimeline? t) =>
        (t?.latestOwnReceipt?.ts ?? 0) >= ts;
    final root = item.threadRootId;
    return covers(state.global) ||
        (root == null
            ? covers(state.mainThread)
            : covers(state.byThread[root]));
  }

  void markRead(InboxItem item) {
    if (isRead(item)) return;
    _unreadIds.remove(item.eventId);
    _readIds.add(item.eventId);
    _saveReadState();
    _changed();
  }

  void markUnread(InboxItem item) {
    if (!isRead(item)) return;
    _readIds.remove(item.eventId);
    _unreadIds.add(item.eventId);
    _saveReadState();
    _changed();
  }

  void markAllRead() {
    final newest = items.firstOrNull?.time.millisecondsSinceEpoch;
    if (newest == null) return;
    if (newest > _readBefore) _readBefore = newest;
    _readIds.clear();
    _unreadIds.clear();
    _saveReadState();
    _changed();
  }

  int _countUnread() => _unread = _items.values.where((i) => !isRead(i)).length;

  void _recount() {
    if (_disposed) return;
    final before = _unread;
    _unread = -1;
    if (_countUnread() != before) notifyListeners();
  }

  void _changed() {
    _sorted = null;
    _unread = -1;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// Runs at most [max] tasks at once.
class _Limiter {
  final int max;
  int _running = 0;
  final _waiting = <Completer<void>>[];

  _Limiter(this.max);

  Future<T> run<T>(Future<T> Function() task) async {
    if (_running < max) {
      _running++;
    } else {
      // The finishing task hands its slot over.
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete();
      } else {
        _running--;
      }
    }
  }
}
