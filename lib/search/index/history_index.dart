import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../home/room_preview.dart';
import '../../matrix/client_setup.dart';
import '../search_filters.dart';
import 'history_store.dart';

/// One page of a room's history, newest first.
typedef HistoryPage = ({List<Event> events, String? end});

/// Reads one page of [room]'s history going back from [from] (the newest
/// messages when null).
typedef HistoryFetcher = Future<HistoryPage> Function(
  Room room,
  String? from,
  int limit,
);

/// Saves the message history of every joined room on this device, so search
/// can look through all of it at once, encrypted rooms included (the server
/// can't search those).
///
/// What it does:
/// 1. Reads each room's history from newest to oldest, a few pages at a
///    time per room so recent messages everywhere are covered first, then
///    keeps going until it reaches the start of every room.
/// 2. Decrypts what it can with this device's keys (and the online key
///    backup, one request per room). The rest is kept encrypted and retried
///    when keys turn up.
/// 3. Adds new messages, edits and deletions as they arrive in sync.
/// 4. After a restart, or a sync that skipped messages, reads back from now
///    to where it last was, so nothing in between is missed.
///
/// It runs only while the app does. Settings › Search shows how far it is
/// and how much space it takes, and can pause it or delete what it saved.
class HistoryIndex extends ChangeNotifier {
  final Client client;

  /// Opens the store's database; replaced in tests.
  final Future<Database> Function() openDatabase;

  /// Reads history from the server; replaced in tests.
  late final HistoryFetcher fetch;

  /// Waits between requests, so the server isn't flooded.
  final Duration pageGap;

  HistoryIndex(
    this.client, {
    required this.openDatabase,
    HistoryFetcher? fetch,
    this.pageGap = const Duration(milliseconds: 150),
  }) {
    this.fetch = fetch ?? _fetchFromServer;
  }

  /// The app's index. Null on web, where there's no SQLite file to keep it in.
  static HistoryIndex? instance;

  static const fileName = 'dampchat-search.sqlite';
  static const _enabledKey = 'search.index.enabled';

  /// Messages requested per page.
  static const pageSize = 200;

  /// Pages read from one room before moving to the next.
  static const pagesPerTurn = 3;

  /// The index on this device, if it's on and open.
  static HistoryIndex? get usable {
    final i = instance;
    return i != null && i.enabled && i._store != null ? i : null;
  }

  /// Creates [instance] and starts it. Not on web.
  static Future<void> startForApp(Client client) async {
    if (kIsWeb) return;
    final index = instance = HistoryIndex(
      client,
      openDatabase: () => openAppDatabase(fileName),
    );
    await index.start();
  }

  HistoryStore? _store;
  HistoryStore? get store => _store;

  bool _enabled = true;

  /// Whether history is kept on this device (Settings › Search).
  bool get enabled => _enabled;

  bool _paused = false;

  /// Reading older history is paused until the app restarts or it's
  /// resumed. New messages are still added.
  bool get paused => _paused;

  final _subs = <StreamSubscription>[];
  Map<String, RoomProgress> _progress = {};

  /// Rooms whose newest messages need reading again (restart, or a sync
  /// that left a gap).
  final _needsCatchUp = <String>{};

  /// Rooms whose online key backup has been fetched this session.
  final _backupFetched = <String>{};

  bool _running = false;
  bool _runAgain = false;
  Timer? _retry;
  bool _disposed = false;

  /// The room being read now, for the status line.
  String? currentRoomId;

  /// Messages saved since the app started.
  int savedThisSession = 0;

  Object? lastError;

  /// Searchable rooms whose whole history has been read.
  int get roomsDone =>
      searchableRooms(client)
          .where((r) => _progress[r.id]?.done ?? false)
          .length;

  int get roomsTotal => searchableRooms(client).length;

  bool get complete => roomsTotal > 0 && roomsDone == roomsTotal;

  bool get running => _running;

  /// Whether [roomId]'s whole history is in the index.
  bool roomComplete(String roomId) => _progress[roomId]?.done ?? false;

  Future<void> start() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_enabledKey) ?? true;
    _subs.add(
      client.onLoginStateChanged.stream.listen((state) {
        if (state == LoginState.loggedOut) {
          unawaited(deleteAll(reopen: true));
        } else if (state == LoginState.loggedIn) {
          unawaited(_open().then((_) => _kick()));
        }
      }),
    );
    _subs.add(client.onTimelineEvent.stream.listen(_onLiveEvent));
    _subs.add(client.onDecryptedTimelineEvent.stream.listen(_onLiveEvent));
    _subs.add(client.onSync.stream.listen(_onSync));
    if (_enabled) {
      await _open();
      _kick();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _open() async {
    if (_store != null || !_enabled) return;
    final userId = client.userID;
    if (userId == null) return;
    final store = await HistoryStore.open(await openDatabase());
    final owner = await store.getMeta('user_id');
    final version = await store.getMeta('schema');
    if (owner != userId || version != '${HistoryStore.schemaVersion}') {
      // Another account's history, or an older layout: start over.
      await store.clear();
      await store.setMeta('user_id', userId);
      await store.setMeta('schema', '${HistoryStore.schemaVersion}');
    }
    _progress = await store.allProgress();
    // Anything new since the last run gets read again from the top.
    _needsCatchUp.addAll(_progress.keys);
    _store = store;
    _notify();
  }

  // ── Settings ──

  /// Turns the index on or off. Off deletes everything it saved.
  Future<void> setEnabled(bool on) async {
    if (on == _enabled) return;
    _enabled = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, on);
    if (on) {
      await _open();
      _kick();
    } else {
      await deleteAll(reopen: false);
    }
    _notify();
  }

  void setPaused(bool paused) {
    _paused = paused;
    if (!paused) _kick();
    _notify();
  }

  /// Deletes the saved history. With [reopen] (and the index on) it starts
  /// reading again from scratch.
  Future<void> deleteAll({bool reopen = true}) async {
    final store = _store;
    _store = null;
    _progress = {};
    _needsCatchUp.clear();
    _backupFetched.clear();
    savedThisSession = 0;
    _notify();
    // Let a page that's being read finish before the file goes.
    // (It may also be waiting for the first sync, which never comes after
    // signing out, so don't wait for long.)
    for (var i = 0; _running && i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (store != null) {
      final path = store.db.path;
      await store.db.close();
      await deleteDatabaseFiles(path);
    }
    if (reopen && _enabled && client.isLogged()) {
      await _open();
      _kick();
    }
    _notify();
  }

  /// Bytes the index takes on disk.
  Future<int?> sizeOnDisk() async {
    final store = _store;
    if (store != null) return databaseFilesSize(store.db.path);
    if (kIsWeb) return null;
    return databaseFilesSize(await appDatabasePath(fileName));
  }

  // ── Live updates ──

  final _liveQueue = <Event>[];
  Timer? _liveFlush;

  void _onLiveEvent(Event e) {
    if (_store == null) return;
    if (!e.eventId.startsWith(r'$')) return; // a local echo
    final room = e.room;
    if (room.membership != Membership.join || room.isSpace) return;
    if (e.type != EventTypes.Redaction &&
        e.type != EventTypes.Encrypted &&
        !isIndexable(e)) {
      return;
    }
    _liveQueue.add(e);
    _liveFlush ??= Timer(const Duration(milliseconds: 500), _flushLive);
  }

  Future<void> _flushLive() async {
    _liveFlush = null;
    final store = _store;
    final events = [..._liveQueue];
    _liveQueue.clear();
    if (store == null || events.isEmpty) return;
    try {
      savedThisSession += await store.addEvents(events);
      _notify();
    } catch (e, s) {
      Logs().w('Could not save new messages to the search index', e, s);
    }
  }

  void _onSync(SyncUpdate sync) {
    if (_store == null) return;
    var kick = false;
    sync.rooms?.join?.forEach((id, update) {
      if (update.timeline?.limited ?? false) {
        // The sync skipped messages: read them from history.
        _needsCatchUp.add(id);
        kick = true;
      }
      if (!_progress.containsKey(id)) kick = true;
    });
    if (kick) _kick();
  }

  // ── Reading history ──

  bool get _active =>
      !_disposed && _enabled && _store != null && client.isLogged();

  void _kick() {
    if (!_active) return;
    if (_running) {
      _runAgain = true;
      return;
    }
    unawaited(_run());
  }

  Future<void> _run() async {
    _running = true;
    _notify();
    try {
      if (client.prevBatch == null) {
        await client.onSync.stream.first;
        if (!_active) return;
      }
      do {
        _runAgain = false;
        if (!_active) break;
        await _store!.forgetRoomsExcept(
          searchableRooms(client).map((r) => r.id).toSet(),
        );
        await _catchUp();
        await _readOlder();
        await _retryUndecrypted();
      } while (_runAgain && _active);
      lastError = null;
    } catch (e, s) {
      Logs().w('Search index stopped', e, s);
      lastError = e;
      // Network trouble, most likely: try again in a minute.
      _retry?.cancel();
      _retry = Timer(const Duration(minutes: 1), _kick);
    } finally {
      _running = false;
      currentRoomId = null;
      _notify();
    }
  }

  List<Room> _roomsByActivity() =>
      searchableRooms(client)
        ..sort((a, b) => roomActivityTime(b).compareTo(roomActivityTime(a)));

  /// Reads each room's newest messages back to where reading last stopped.
  Future<void> _catchUp() async {
    for (final room in _roomsByActivity()) {
      if (!_active) return;
      final p = _progress[room.id];
      if (p == null || p.headTs == null) continue; // not started: [_readOlder]
      if (!_needsCatchUp.remove(room.id)) continue;
      final last = room.lastEvent?.originServerTs.millisecondsSinceEpoch;
      if (last != null && last <= p.headTs!) continue;
      currentRoomId = room.id;
      _notify();
      String? from;
      int? newHead;
      while (_active) {
        final page = await _readPage(room, from);
        newHead ??= _newestTs(page.events) ?? p.headTs;
        final oldest =
            page.events.lastOrNull?.originServerTs.millisecondsSinceEpoch;
        if (page.end == null ||
            page.events.isEmpty ||
            (oldest != null && oldest <= p.headTs!)) {
          break;
        }
        from = page.end;
      }
      if (!_active) return;
      await _save(room.id, (_progress[room.id] ?? p).copyWith(headTs: newHead));
    }
  }

  /// Reads older history, a few pages per room in turn, until every room is
  /// read to its start.
  Future<void> _readOlder() async {
    while (_active && !_paused) {
      final rooms = _roomsByActivity()
          .where((r) => !(_progress[r.id]?.done ?? false))
          .toList();
      if (rooms.isEmpty) return;
      for (final room in rooms) {
        for (var i = 0; i < pagesPerTurn; i++) {
          if (!_active || _paused) return;
          if (!await _readOlderPage(room)) break;
        }
      }
    }
  }

  /// Reads the next older page of [room]. False once it reached the start.
  Future<bool> _readOlderPage(Room room) async {
    currentRoomId = room.id;
    final p = _progress[room.id] ?? const RoomProgress();
    final first = p.headTs == null;
    final page = await _readPage(room, first ? null : p.backToken);
    final done = page.end == null || page.events.isEmpty;
    await _save(
      room.id,
      RoomProgress(
        backToken: page.end ?? p.backToken,
        done: done,
        headTs: first
            ? _newestTs(page.events) ?? DateTime.now().millisecondsSinceEpoch
            : p.headTs,
      ),
    );
    return !done;
  }

  Future<void> _save(String roomId, RoomProgress p) async {
    _progress[roomId] = p;
    await _store?.saveProgress(roomId, p);
    _notify();
  }

  static int? _newestTs(List<Event> events) =>
      events.firstOrNull?.originServerTs.millisecondsSinceEpoch;

  /// Fetches, decrypts and saves one page.
  Future<HistoryPage> _readPage(Room room, String? from) async {
    final page = await _withRateLimit(() => fetch(room, from, pageSize));
    final events = <Event>[];
    for (final e in page.events) {
      events.add(await _decrypt(e));
    }
    final store = _store;
    if (store != null) savedThisSession += await store.addEvents(events);
    _notify();
    if (pageGap > Duration.zero) await Future<void>.delayed(pageGap);
    return (events: events, end: page.end);
  }

  Future<T> _withRateLimit<T>(Future<T> Function() request) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await request();
      } on MatrixException catch (e) {
        final wait = e.retryAfterMs;
        if (e.error != MatrixError.M_LIMIT_EXCEEDED || attempt >= 5) rethrow;
        await Future<void>.delayed(
          Duration(milliseconds: wait ?? 5000 * (attempt + 1)),
        );
      }
    }
  }

  Future<HistoryPage> _fetchFromServer(
    Room room,
    String? from,
    int limit,
  ) async {
    final resp = await client.getRoomEvents(
      room.id,
      Direction.b,
      from: from,
      limit: limit,
      filter: jsonEncode({
        'types': [EventTypes.Message, EventTypes.Encrypted, EventTypes.Sticker],
        'lazy_load_members': true,
      }),
    );
    return (
      events: [for (final e in resp.chunk) Event.fromMatrixEvent(e, room)],
      end: resp.end,
    );
  }

  // ── Decryption ──

  /// Decrypts [e] with the keys this device has, fetching the room's keys
  /// from the online backup once if one is missing. Never asks other
  /// devices: thousands of old messages would mean thousands of requests.
  Future<Event> _decrypt(Event e) async {
    final enc = client.encryption;
    if (enc == null || e.type != EventTypes.Encrypted) return e;
    try {
      var out = await _decryptLocal(enc, e);
      if (out.type == EventTypes.Encrypted &&
          _backupFetched.add(e.room.id) &&
          await enc.keyManager.isCached()) {
        try {
          await enc.keyManager.loadAllKeysFromRoom(e.room.id);
        } catch (err) {
          Logs().v('No backed up keys for ${e.room.id}: $err');
        }
        out = await _decryptLocal(enc, e);
      }
      return out;
    } catch (err) {
      return e;
    }
  }

  Future<Event> _decryptLocal(Encryption enc, Event e) async {
    final sessionId = e.content.tryGet<String>('session_id');
    if (sessionId != null) {
      await enc.keyManager.loadInboundGroupSession(e.room.id, sessionId);
    }
    final out = enc.decryptRoomEventSync(e);
    return out.type == EventTypes.Encrypted ? e : out;
  }

  /// Tries the messages that couldn't be decrypted before: keys may have
  /// arrived since (key backup restored, another device shared them).
  Future<void> _retryUndecrypted() async {
    final store = _store;
    final enc = client.encryption;
    if (store == null || enc == null) return;
    for (final roomId in await store.roomsWithUndecrypted()) {
      final room = client.getRoomById(roomId);
      if (room == null || !_active) continue;
      final failedSessions = <String>{};
      var after = -1;
      while (_active) {
        final batch = await store.undecrypted(roomId, afterTs: after);
        if (batch.isEmpty) break;
        final fixed = <Event>[];
        for (final json in batch) {
          final e = Event.fromJson(json, room);
          after = e.originServerTs.millisecondsSinceEpoch;
          final session = e.content.tryGet<String>('session_id') ?? '';
          if (failedSessions.contains(session)) continue;
          final d = await _decrypt(e);
          if (d.type == EventTypes.Encrypted) {
            failedSessions.add(session);
          } else {
            fixed.add(d);
          }
        }
        if (fixed.isNotEmpty) {
          // Saving the decrypted copy replaces the encrypted row; one that
          // turned out to be something else (a reaction) is dropped.
          await store.db.transaction((txn) async {
            for (final e in fixed) {
              await txn.delete(
                'messages',
                where: 'event_id = ? AND decrypted = 0',
                whereArgs: [e.eventId],
              );
            }
          });
          await store.addEvents(fixed);
          _notify();
        }
        if (batch.length < 200) break;
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}

/// SQLite keeps a database in up to three files.
const _sqliteSuffixes = ['', '-wal', '-shm', '-journal'];

Future<int?> databaseFilesSize(String path) async {
  if (kIsWeb) return null;
  var total = 0;
  for (final s in _sqliteSuffixes) {
    final f = File('$path$s');
    if (await f.exists()) total += await f.length();
  }
  return total;
}

Future<void> deleteDatabaseFiles(String path) async {
  for (final s in _sqliteSuffixes) {
    final f = File('$path$s');
    try {
      if (await f.exists()) await f.delete();
    } catch (e) {
      Logs().w('Could not delete $path$s', e);
    }
  }
}
