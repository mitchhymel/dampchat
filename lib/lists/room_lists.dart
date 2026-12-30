import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'list_state.dart';

/// Shared lists live in the room itself: every change is a (normally
/// encrypted) event of this type. See docs/shared-lists.md.
const listsEventType = 'com.dampchat.lists';

/// The event all of a room's list events point at: its creation event, the
/// one event every member of every room can name.
String? _anchorId(Room room) {
  final create = room.getState(EventTypes.RoomCreate);
  if (create is MatrixEvent) return create.eventId;
  // Since room version 12 the room's id is its creation event's id.
  return room.id.startsWith('!') && !room.id.contains(':')
      ? '\$${room.id.substring(1)}'
      : null;
}

/// Whether [event] is a change to a room's lists, readable or not. They
/// aren't messages, so nothing should show or announce them as such.
bool isListsEvent(Event event) =>
    event.type == listsEventType ||
    event.type == EventTypes.Encrypted &&
        event.relationshipType == RelationshipTypes.edit &&
        event.relationshipEventId != null &&
        event.relationshipEventId == _anchorId(event.room);

bool _fromThisDevice(Event event) =>
    event.senderId == event.room.client.userID &&
    event.content['device'] == event.room.client.deviceID;

/// Whether the user may change [room]'s lists: anyone who may post there.
bool canEditLists(Room room) =>
    room.canSendDefaultMessages &&
    (room.encrypted || room.canSendEvent(listsEventType));

/// One page of a room's list events, newest first.
typedef ListsPageFetcher =
    Future<({List<MatrixEvent> events, String? next})> Function(
      Room room,
      String anchor,
      String? from,
    );

/// Sends one list event and returns its id, or null if it couldn't be sent
/// (yet). Throws if it never will be.
typedef ListsSender = Future<String?> Function(
  Room room,
  Map<String, Object?> content,
  String txid,
);

/// Keeps every opened room's lists up to date, and answers members who
/// can't read a room's older changes. One per account, started by the home
/// page.
class ListsHub {
  static final _hubs = Expando<ListsHub>();

  static ListsHub of(Client client) => _hubs[client] ??= ListsHub(client);

  /// Makes [hub] the one the app uses for its client.
  @visibleForTesting
  static void use(ListsHub hub) => _hubs[hub.client] = hub;

  @visibleForTesting
  ListsHub(
    this.client, {
    this.fetch = _fetchPage,
    this.send = _sendEvent,
    this.answerDelay = const Duration(seconds: 2),
    this.saveDelay = const Duration(milliseconds: 500),
  }) {
    _subs
      ..add(client.onTimelineEvent.stream.listen(_onEvent))
      ..add(client.onDecryptedTimelineEvent.stream.listen(_onEvent))
      ..add(client.onSync.stream.listen(_onSync))
      ..add(
        client.onLoginStateChanged.stream.listen((state) {
          if (state == LoginState.loggedOut) unawaited(_forgetAll());
        }),
      );
    ready = _loadUnsaved();
  }

  final Client client;
  final ListsPageFetcher fetch;
  final ListsSender send;

  /// The least time before answering someone who can't read the lists. A
  /// random wait comes on top, so not every member answers at once.
  final Duration answerDelay;

  /// How long changes are gathered before they're sent as one event.
  final Duration saveDelay;

  final _subs = <StreamSubscription>[];
  final _rooms = <String, RoomLists>{};
  final _store = SharedPreferencesAsync();
  Future<void> _writes = Future.value();
  bool _disposed = false;

  /// Completes once changes left unsent by an earlier run are loaded.
  late final Future<void> ready;

  /// The newest join seen in rooms whose lists aren't loaded.
  final _joins = <String, int>{};

  String? _userId;
  String get _user => _userId ??= client.userID ?? '';
  String get _unsavedKey => 'lists.unsaved.$_user';
  String _cacheKey(String roomId) => 'lists.cache.$_user.$roomId';

  RoomLists room(Room room) =>
      _rooms.putIfAbsent(room.id, () => RoomLists._(this, room));

  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    for (final r in _rooms.values) {
      r._stop();
    }
  }

  void _onEvent(Event event) {
    final room = event.room;
    if (event.type == EventTypes.RoomMember) {
      if (event.stateKey == client.userID ||
          event.content['membership'] != 'join' ||
          event.prevContent?['membership'] == 'join') {
        return;
      }
      final ts = event.originServerTs.millisecondsSinceEpoch;
      final lists = _rooms[room.id];
      if (lists != null) {
        lists._memberJoined(ts);
      } else {
        _joins[room.id] = ts;
      }
      return;
    }
    if (!isListsEvent(event) || !event.eventId.startsWith(r'$')) return;
    final lists = _rooms[room.id];
    if (lists != null) {
      lists._onLive(event);
    } else if (event.content['kind'] == 'request' && !_fromThisDevice(event)) {
      unawaited(this.room(room).load());
    }
  }

  void _onSync(SyncUpdate sync) {
    sync.rooms?.join?.forEach((id, update) {
      if (update.timeline?.limited ?? false) _rooms[id]?._missedEvents();
    });
    sync.rooms?.leave?.forEach((id, _) {
      _rooms.remove(id)?._stop();
      _saveCache(id, const {});
      _saveUnsaved();
    });
    for (final r in _rooms.values) {
      r._reachedServer();
    }
  }

  // ── On this device ──

  /// Changes made offline are kept across restarts and sent when the app
  /// next runs.
  Future<void> _loadUnsaved() async {
    try {
      await client.roomsLoading;
      if (_user.isEmpty) return;
      final raw = await _store.getString(_unsavedKey);
      final json = raw == null ? null : jsonDecode(raw);
      if (json is! Map) return;
      for (final MapEntry(key: id, value: ops) in json.entries) {
        final room = client.getRoomById(id as String);
        if (room == null || ops is! List) continue;
        this.room(room)._restoreUnsaved(ops);
      }
    } catch (e, s) {
      Logs().w('Could not load unsaved list changes', e, s);
    }
  }

  void _saveUnsaved() => _write(() async {
    final all = {
      for (final MapEntry(:key, :value) in _rooms.entries)
        if (value._unsavedJson() case final ops when ops.isNotEmpty) key: ops,
    };
    if (all.isEmpty) {
      await _store.remove(_unsavedKey);
    } else {
      await _store.setString(_unsavedKey, jsonEncode(all));
    }
  });

  void _saveCache(String roomId, Map<String, Object?> snapshot) =>
      _write(() async {
        if (snapshot.isEmpty) {
          await _store.remove(_cacheKey(roomId));
        } else {
          await _store.setString(_cacheKey(roomId), jsonEncode(snapshot));
        }
      });

  Future<Object?> _readCache(String roomId) async {
    try {
      final raw = await _store.getString(_cacheKey(roomId));
      return raw == null ? null : jsonDecode(raw);
    } catch (e) {
      return null;
    }
  }

  /// One write after the other, so an older one can't land last.
  Future<void> _write(Future<void> Function() write) =>
      _writes = _writes.then((_) async {
        // After loading, or it would overwrite what's about to be loaded.
        await ready;
        if (_user.isEmpty || _disposed) return;
        try {
          await write();
        } catch (e) {
          Logs().w('Could not save lists on this device', e);
        }
      });

  /// Signed out: nothing of the lists stays on the device.
  Future<void> _forgetAll() async {
    final user = _user;
    for (final r in _rooms.values) {
      r._stop();
    }
    _rooms.clear();
    _joins.clear();
    await _writes;
    try {
      for (final key in await _store.getKeys()) {
        if (key == 'lists.unsaved.$user' ||
            key.startsWith('lists.cache.$user.')) {
          await _store.remove(key);
        }
      }
    } catch (e) {
      Logs().w('Could not delete saved lists', e);
    }
    _userId = null;
  }

  // ── Server ──

  static Future<({List<MatrixEvent> events, String? next})> _fetchPage(
    Room room,
    String anchor,
    String? from,
  ) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final resp = await room.client.getRelatingEventsWithRelType(
          room.id,
          anchor,
          RelationshipTypes.edit,
          from: from,
          limit: 100,
          dir: Direction.b,
        );
        return (events: resp.chunk, next: resp.nextBatch);
      } on MatrixException catch (e) {
        if (e.error != MatrixError.M_LIMIT_EXCEEDED || attempt >= 4) rethrow;
        await Future<void>.delayed(
          Duration(milliseconds: e.retryAfterMs ?? 3000 * (attempt + 1)),
        );
      }
    }
  }

  /// Through the room's normal sending queue (which encrypts), without
  /// showing anything in the timeline while it's on its way.
  static Future<String?> _sendEvent(
    Room room,
    Map<String, Object?> content,
    String txid,
  ) => room.sendEvent(
    {...content},
    type: listsEventType,
    txid: txid,
    displayPendingEvent: false,
  );
}

/// A change made on this device, until it comes back from the server.
class _Change {
  /// Also the transaction id, so sending it again can't apply it twice.
  final String id;
  Map<String, Object?> patch;

  /// Once it has been tried it must stay as it is, to keep [id] honest.
  bool tried;
  bool sent = false;

  _Change(this.id, this.patch, {this.tried = false});
}

/// The lists of one room.
///
/// How it's stored: a stream of events, each carrying a change (see
/// [ListsState]), a snapshot of everything, or a request for one. They all
/// relate to the room's creation event, so one `/relations` call finds
/// them whoever sent them, in any room, without a room admin having to
/// allow anything. The relation is `m.replace`, which servers and clients
/// already treat as "not a new message": no notification, no unread count,
/// and nothing in the timeline of apps that don't know lists. (An edit of
/// a state event is itself ignored, as the spec asks.)
class RoomLists extends ChangeNotifier {
  RoomLists._(this._hub, this.room) {
    _lastNeed = _hub._joins.remove(room.id) ?? 0;
  }

  final ListsHub _hub;
  final Room room;

  static RoomLists of(Room room) => ListsHub.of(room.client).room(room);

  /// Changes since the last full snapshot before a new one is sent, which
  /// keeps loading fast.
  static const compactAfter = 150;

  static const _maxPages = 200;

  /// What the server has, as far as it's loaded.
  var _state = ListsState();
  final _changes = <_Change>[];
  List<SharedList>? _view;

  /// A list just made elsewhere (the composer's + menu) for the open Lists
  /// page to show. The page clears it.
  final toOpen = ValueNotifier<String?>(null);

  bool _cacheRead = false;
  bool _loaded = false;
  bool _stale = false;
  Future<void>? _loading;
  Object? _error;
  DateTime _failedAt = DateTime(0);

  /// Events that arrived while a load was running.
  List<Event>? _arrived;

  // About the loaded stretch of the stream.
  String? _head;
  int _sinceSnapshot = 0;

  /// Whether the loaded stretch goes back to a full snapshot or to the
  /// very first list event.
  bool _complete = false;

  /// Changes that can't be decrypted, and when they were sent.
  final _unreadable = <String, int>{};

  /// The newest snapshot, the newest join or request by someone else, and
  /// this account's newest request.
  int _lastSnapshot = 0;
  int _lastNeed = 0;
  int _lastOwnRequest = 0;
  final _snapshotParts = <String, Set<int>>{};
  final _seen = <String>{};

  Timer? _saveTimer;
  Timer? _retryTimer;
  Timer? _answerTimer;
  Timer? _cacheTimer;
  bool _saving = false;
  int _failures = 0;
  String? _problem;
  bool _stopped = false;

  Client get client => room.client;

  /// Lists with this device's unsent changes in, most recently changed
  /// first.
  List<SharedList> get lists => _view ??= () {
    if (_changes.isEmpty) return _state.view();
    final state = _state.copy();
    for (final c in _changes) {
      state.applyPatch(c.patch, Stamp.pending);
    }
    return state.view();
  }();

  SharedList? list(String id) => lists.where((l) => l.id == id).firstOrNull;

  /// The first load is still running and there's nothing saved to show.
  bool get loading => !_loaded && _error == null;

  /// Why the lists couldn't be loaded, if so.
  Object? get error => _error;

  /// Why changes aren't saved yet, or null when all is well.
  String? get saveProblem => _problem;

  /// Some changes can't be read on this device, and no later snapshot
  /// makes up for them.
  bool get missingChanges {
    if (!_loaded) return false;
    if (_unreadable.values.any((ts) => ts > _lastSnapshot)) return true;
    return !_complete && _lastSnapshot == 0 && _state.hasOrphans;
  }

  // ── Loading ──

  /// Loads the lists if they aren't yet, or changes were missed.
  Future<void> load() {
    if (_loaded && !_stale) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    if (!_cacheRead) {
      _cacheRead = true;
      final cached = await _hub._readCache(room.id);
      if (cached != null && !_loaded) {
        _state.applySnapshot(cached, Stamp.pending);
        _changed();
      }
    }
    // Sent before this load starts: the load sees them, or they never were.
    final sentBefore = _changes.where((c) => c.sent).toSet();
    _arrived = [];
    try {
      await room.postLoad();
      final anchor = await _anchor();
      final fresh = _Scan();
      String? from;
      for (var page = 0; page < _maxPages; page++) {
        final (:events, :next) = await _hub.fetch(room, anchor, from);
        if (_stopped) return;
        var done = false;
        for (final raw in events) {
          if (fresh.stopAt.contains(raw.eventId)) {
            fresh.complete = true;
            done = true;
            break;
          }
          await _read(Event.fromMatrixEvent(raw, room), fresh);
        }
        from = next;
        if (done || from == null) break;
      }
      if (_stopped) return;
      fresh.complete |= fresh.head == null
          ? _seesWholeHistory
          : fresh.oldestIsFirst;
      _adopt(fresh);
      _changes.removeWhere(sentBefore.contains);
      _loaded = true;
      _stale = false;
      _error = null;
      final arrived = _arrived!;
      _arrived = null;
      arrived.forEach(_applyLive);
      _changed();
      _saveCacheSoon();
      _answerIfNeeded();
      // The server can be reached: no need to wait out a failed save.
      _retryTimer?.cancel();
      _saveSoon();
    } catch (e, s) {
      Logs().w('Could not load lists', e, s);
      _error = e;
      _failedAt = DateTime.now();
      if (_hasUnsaved) _problem = _unsavedText;
      final arrived = _arrived;
      _arrived = null;
      arrived?.forEach(_applyLive);
      _stale = true;
      if (!_stopped) _changed();
    }
  }

  Future<String> _anchor() async {
    final known = _anchorId(room);
    if (known != null) return known;
    final state = await client.getRoomState(room.id);
    return state.firstWhere((e) => e.type == EventTypes.RoomCreate).eventId;
  }

  /// Reads one event of the stream, newest to oldest, into [scan].
  Future<void> _read(Event raw, _Scan scan) async {
    scan.head ??= raw.eventId;
    scan.seen.add(raw.eventId);
    var event = raw;
    if (event.type == EventTypes.Encrypted) {
      event = await _decrypt(event, scan);
    }
    _applyTo(event, scan, live: false);
  }

  Future<Event> _decrypt(Event event, _Scan scan) async {
    final encryption = client.encryption;
    if (encryption == null) return event;
    var out = await encryption.decryptRoomEvent(event);
    if (out.type == EventTypes.Encrypted && !scan.askedBackup) {
      scan.askedBackup = true;
      try {
        if (await encryption.keyManager.isCached()) {
          await encryption.keyManager.loadAllKeysFromRoom(room.id);
          out = await encryption.decryptRoomEvent(event);
        }
      } catch (e) {
        Logs().v('No backed up keys for the lists', e);
      }
    }
    return out;
  }

  /// Applies one event to [scan] (a load, or what's loaded). The order
  /// only matters for the bookkeeping, not for the lists.
  void _applyTo(Event event, _Scan scan, {required bool live}) {
    final ts = event.originServerTs.millisecondsSinceEpoch;
    if (!live) scan.oldestIsFirst = false;
    if (event.type == EventTypes.Encrypted) {
      scan.unreadable[event.eventId] = ts;
      return;
    }
    if (event.type != listsEventType || event.redacted) return;
    final content = event.content;
    final stamp = Stamp.of(event.originServerTs, event.eventId);
    final mine = event.senderId == client.userID;
    if (!live) scan.oldestIsFirst = content['first'] == true;
    switch (content['kind']) {
      case 'change':
        scan.state.applyPatch(content['lists'], stamp);
        scan.sinceSnapshot++;
        final op = content['op'];
        if (mine && op is String) _changes.removeWhere((c) => c.id == op);
      case 'snapshot':
        scan.state.applySnapshot(content['lists'], stamp);
        final id = content['id'], part = content['part'];
        final parts = content['parts'];
        if (id is! String || part is! int || parts is! int) return;
        final got = scan.parts.putIfAbsent(
          '${event.senderId}|$id',
          () => <int>{},
        );
        got.add(part);
        if (parts < 1 || got.length < parts) return;
        if (ts > scan.lastSnapshot) scan.lastSnapshot = ts;
        final base = content['base'];
        if (base is! String) return;
        scan.stopAt.add(base);
        if (live) {
          scan.sinceSnapshot = 0;
          scan.complete = true;
        }
      case 'request':
        if (mine && ts > scan.lastOwnRequest) scan.lastOwnRequest = ts;
        // Another device of this account may be the one asking.
        if (ts > scan.lastNeed && !_fromThisDevice(event)) {
          scan.lastNeed = ts;
        }
    }
  }

  void _adopt(_Scan scan) {
    _state = scan.state;
    _head = scan.head;
    _sinceSnapshot = scan.sinceSnapshot;
    _complete = scan.complete;
    _unreadable
      ..clear()
      ..addAll(scan.unreadable);
    _lastSnapshot = scan.lastSnapshot;
    _lastNeed = max(_lastNeed, scan.lastNeed);
    _lastOwnRequest = scan.lastOwnRequest;
    _snapshotParts
      ..clear()
      ..addAll(scan.parts);
    _seen
      ..clear()
      ..addAll(scan.seen);
  }

  void _onLive(Event event) {
    final waiting = _arrived;
    if (waiting != null) {
      waiting.add(event);
      return;
    }
    if (!_loaded) {
      // Not loaded, or the load failed: loading finds it.
      return;
    }
    _applyLive(event);
    _changed();
    _saveCacheSoon();
    _answerIfNeeded();
  }

  void _applyLive(Event event) {
    final decrypted = _unreadable.containsKey(event.eventId);
    // The load that just finished may have had it already.
    if (!decrypted && !_seen.add(event.eventId)) return;
    if (event.type != EventTypes.Encrypted) _unreadable.remove(event.eventId);
    if (!decrypted) _head = event.eventId;
    final scan = _Scan()
      ..state = _state
      ..unreadable = _unreadable
      ..parts = _snapshotParts
      ..sinceSnapshot = _sinceSnapshot
      ..complete = _complete
      ..lastSnapshot = _lastSnapshot
      ..lastNeed = _lastNeed
      ..lastOwnRequest = _lastOwnRequest;
    _applyTo(event, scan, live: true);
    _sinceSnapshot = scan.sinceSnapshot;
    _complete = scan.complete;
    _lastSnapshot = scan.lastSnapshot;
    _lastNeed = scan.lastNeed;
    _lastOwnRequest = scan.lastOwnRequest;
  }

  /// A sync left a gap: load again, now if someone's looking.
  void _missedEvents() {
    _stale = true;
    if (hasListeners) unawaited(load());
  }

  bool get _hasUnsaved => _changes.any((c) => !c.sent);

  void _reachedServer() {
    if (_error != null &&
        (hasListeners || _hasUnsaved) &&
        DateTime.now().difference(_failedAt) > const Duration(seconds: 15)) {
      unawaited(load());
    }
    if (_problem != null && _failures > 0 && !_saving) {
      _retryTimer?.cancel();
      unawaited(_save());
    }
  }

  void _changed() {
    _view = null;
    if (!_stopped) notifyListeners();
  }

  void _saveCacheSoon() {
    _cacheTimer ??= Timer(const Duration(seconds: 1), () {
      _cacheTimer = null;
      if (!_stopped) {
        _hub._saveCache(room.id, _state.toSnapshot(DateTime.now()));
      }
    });
  }

  // ── Changing ──

  static final _random = Random.secure();
  static String _newId([int length = 12]) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return [
      for (var i = 0; i < length; i++) chars[_random.nextInt(chars.length)],
    ].join();
  }

  /// Makes a list and returns its id.
  String createList(String name) {
    final id = _newId();
    _change({
      id: {'name': name.trim(), 'removed': false},
    });
    return id;
  }

  void renameList(String listId, String name) => _change({
    listId: {'name': name.trim()},
  });

  void removeList(String listId) => _change({
    listId: {'removed': true},
  });

  /// Adds [texts] to the end of the list. Blank ones are skipped.
  void addItems(String listId, Iterable<String> texts) {
    var order =
        list(listId)?.items
            .map((i) => i.order)
            .fold<num>(0, (a, b) => max(a, b)) ??
        0;
    final items = {
      for (final text in texts.map((t) => t.trim()))
        if (text.isNotEmpty)
          _newId(10): {
            'text': text,
            'checked': false,
            'removed': false,
            'order': order = order.floor() + 1,
          },
    };
    if (items.isEmpty) return;
    _change({
      listId: {'items': items},
    });
  }

  void setItemText(String listId, String itemId, String text) =>
      _changeItems(listId, {
        itemId: {'text': text.trim()},
      });

  void setChecked(String listId, Iterable<String> itemIds, bool checked) =>
      _changeItems(listId, {
        for (final id in itemIds) id: {'checked': checked},
      });

  void removeItems(String listId, Iterable<String> itemIds) =>
      _changeItems(listId, {
        for (final id in itemIds) id: {'removed': true},
      });

  /// Puts removed items back as they were.
  void restoreItems(String listId, Iterable<SharedListItem> items) =>
      _changeItems(listId, {
        for (final i in items)
          i.id: {
            'text': i.text,
            'checked': i.checked,
            'removed': false,
            'order': i.order,
          },
      });

  void _changeItems(String listId, Map<String, Object?> items) {
    if (items.isEmpty) return;
    _change({
      listId: {'items': items},
    });
  }

  void _change(Map<String, Object?> patch) {
    final last = _changes.lastOrNull;
    if (last != null && !last.tried) {
      last.patch = ListsState.mergePatches(last.patch, patch);
    } else {
      _changes.add(_Change(client.generateUniqueTransactionId(), patch));
    }
    _changed();
    _hub._saveUnsaved();
    _saveSoon();
  }

  List<Object> _unsavedJson() => [
    for (final c in _changes)
      if (!c.sent) {'op': c.id, 'lists': c.patch, if (c.tried) 'tried': true},
  ];

  void _restoreUnsaved(List ops) {
    final restored = <_Change>[
      for (final op in ops)
        if (op case {'op': final String id, 'lists': final Map lists})
          _Change(id, lists.cast(), tried: op['tried'] == true),
    ];
    if (restored.isEmpty) return;
    _changes.insertAll(0, restored);
    _changed();
    // Loading also saves what's waiting.
    unawaited(load().then((_) => _saveSoon()));
  }

  void _saveSoon() {
    if (_stopped || !_hasUnsaved) return;
    // Loading first tells whether this is the room's first list event.
    if (!_loaded) {
      unawaited(load());
      if (_error == null) return;
    }
    if (_retryTimer?.isActive ?? false) return;
    _saveTimer ??= Timer(_hub.saveDelay, () {
      _saveTimer = null;
      unawaited(_save());
    });
  }

  static const _unsavedText =
      "Not saved yet. It'll be sent once the server can be reached.";

  /// Tries again now, e.g. from the "not saved" notice.
  Future<void> retrySave() {
    _retryTimer?.cancel();
    return _save();
  }

  Future<void> _save() async {
    if (_saving || _stopped) return;
    _saving = true;
    // Slow enough to be worth mentioning.
    final slow = Timer(const Duration(seconds: 6), () {
      _problem ??= 'Not saved yet. Trying to reach the server…';
      _changed();
    });
    try {
      while (true) {
        final change = _changes.where((c) => !c.sent).firstOrNull;
        if (change == null || _stopped) break;
        if (!canEditLists(room)) {
          _giveUp(change);
          continue;
        }
        change.tried = true;
        // A big paste may not fit in one event.
        final pieces = ListsState.split(change.patch);
        if (pieces.length > 1) {
          final i = _changes.indexOf(change);
          _changes.replaceRange(i, i + 1, [
            for (final p in pieces)
              _Change(client.generateUniqueTransactionId(), p),
          ]);
          _hub._saveUnsaved();
          continue;
        }
        _hub._saveUnsaved();
        String? id;
        try {
          id = await _post({
            'kind': 'change',
            'op': change.id,
            if (_isFirst) 'first': true,
            'lists': change.patch,
          }, change.id);
        } on MatrixException catch (e) {
          if (e.error != MatrixError.M_FORBIDDEN) rethrow;
          _giveUp(change);
          continue;
        } on EventTooLarge {
          _giveUp(change);
          continue;
        }
        if (id == null) throw Exception('The server did not take the change');
        change.sent = true;
        // It came back in a sync before the request returned.
        if (_seen.contains(id)) _changes.remove(change);
        _failures = 0;
        _problem = null;
        _hub._saveUnsaved();
        _changed();
      }
      if (_loaded &&
          _complete &&
          _sinceSnapshot >= compactAfter &&
          _unreadable.isEmpty) {
        _sinceSnapshot = 0;
        await _postSnapshot();
      }
    } catch (e) {
      Logs().i('Could not save a list change', e);
      _failures++;
      _problem = _unsavedText;
      final wait = min(5 * (1 << min(_failures, 5)), 120);
      _retryTimer?.cancel();
      _retryTimer = Timer(Duration(seconds: wait), () => unawaited(_save()));
      _changed();
    } finally {
      slow.cancel();
      _saving = false;
      // Changed while a snapshot was on its way.
      if (_failures == 0) _saveSoon();
    }
  }

  /// The server will never take [change] (no longer allowed to post).
  void _giveUp(_Change change) {
    _changes.remove(change);
    _failures = 0;
    _problem = "You can't change the lists in this room.";
    _hub._saveUnsaved();
    _changed();
  }

  Future<String?> _post(Map<String, Object?> content, String txid) async =>
      _hub.send(room, {
        'v': 1,
        ...content,
        'm.relates_to': {
          'rel_type': RelationshipTypes.edit,
          'event_id': await _anchor(),
        },
      }, txid);

  /// Whether nothing list-related was ever sent here, for all this device
  /// can tell. Someone who joined a room that hides its past from new
  /// members can't tell.
  bool get _isFirst => _loaded && _head == null && _seesWholeHistory;

  bool get _seesWholeHistory {
    final create = room.getState(EventTypes.RoomCreate);
    return create?.senderId == client.userID || _pastIsOpen;
  }

  /// Whether new members get to see what was sent before they joined.
  bool get _pastIsOpen {
    bool open(Object? visibility) =>
        visibility == null ||
        visibility == 'shared' ||
        visibility == 'world_readable';
    final state = room.getState(EventTypes.HistoryVisibility);
    if (!open(state?.content['history_visibility'])) return false;
    return state is! Event || open(state.prevContent?['history_visibility']);
  }

  // ── Members who can't read older changes ──

  /// Someone who joined (or signed in on a new device) after a change was
  /// sent may not have the key to read it. A snapshot is encrypted for
  /// everyone in the room now, so sending one shows them all lists.
  void _memberJoined(int ts) {
    // They can read everything themselves.
    if (!room.encrypted && _pastIsOpen) return;
    if (ts <= _lastNeed) return;
    _lastNeed = ts;
    _answerIfNeeded();
  }

  bool get _shouldAnswer =>
      _loaded &&
      !_stale &&
      !_stopped &&
      _lastNeed > _lastSnapshot &&
      !_state.isEmpty &&
      !missingChanges &&
      canEditLists(room);

  void _answerIfNeeded() {
    if (!_shouldAnswer || (_answerTimer?.isActive ?? false)) return;
    // Whoever's wait ends first answers; the others see it and don't.
    // Those who may not know every list wait longest.
    final base = _hub.answerDelay * (_complete ? 1 : 6);
    final wait = base + base * (_random.nextDouble() * 4);
    _answerTimer = Timer(wait, () async {
      if (!_shouldAnswer) return;
      try {
        await _postSnapshot();
      } catch (e) {
        Logs().i('Could not send the lists to a new member', e);
      }
    });
  }

  Future<void> _postSnapshot() async {
    final pieces = ListsState.split(_state.toSnapshot(DateTime.now()));
    final id = _newId();
    // Everything up to here is in the snapshot, so loading can stop at it.
    final base = _complete && _unreadable.isEmpty ? _head : null;
    for (var i = 0; i < pieces.length; i++) {
      final sent = await _post({
        'kind': 'snapshot',
        'id': id,
        'part': i + 1,
        'parts': pieces.length,
        'base': ?base,
        'lists': pieces[i],
      }, client.generateUniqueTransactionId());
      if (sent == null) return;
    }
  }

  /// Asks the room for a snapshot when this device can't read all lists.
  /// Called when the user opens the lists, and only once per gap: the
  /// request stays in the room, so whoever comes online next answers it.
  Future<void> askForMissing() async {
    await load();
    if (!_loaded || _stopped || !canEditLists(room)) return;
    final hidden =
        // Nothing to see in a room that hides its past: there may be lists.
        _lastSnapshot == 0 && _head == null && !_seesWholeHistory;
    if (!missingChanges && !hidden) return;
    final newest = _unreadable.values.fold(0, max);
    if (_lastOwnRequest > 0 && _lastOwnRequest >= newest) return;
    _lastOwnRequest = DateTime.now().millisecondsSinceEpoch;
    try {
      await _post({
        'kind': 'request',
        'device': client.deviceID,
      }, client.generateUniqueTransactionId());
    } catch (e) {
      Logs().i('Could not ask for the lists', e);
    }
  }

  void _stop() {
    _stopped = true;
    for (final t in [_saveTimer, _retryTimer, _answerTimer, _cacheTimer]) {
      t?.cancel();
    }
  }
}

/// What a pass over the stream has found so far.
class _Scan {
  var state = ListsState();
  var unreadable = <String, int>{};
  var parts = <String, Set<int>>{};
  final seen = <String>{};

  /// Everything up to these events is in a snapshot already read.
  final stopAt = <String>{};
  String? head;
  int sinceSnapshot = 0;
  bool complete = false;
  bool oldestIsFirst = false;
  bool askedBackup = false;
  int lastSnapshot = 0;
  int lastNeed = 0;
  int lastOwnRequest = 0;
}
