import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'index/history_index.dart';
import 'index/history_store.dart';
import 'search_filters.dart';

/// How many messages to pull from the server per encrypted room on each
/// pass of the on-device search.
const _localPageSize = 250;

/// Rooms searched on this device at once.
const _localConcurrency = 3;

/// Server results per page.
const _serverPageSize = 30;

/// Results read from the on-device index per page.
const _indexPageSize = 100;

/// With a date range in the past, how many server pages (all newer than the
/// range) to skip through on their own before waiting for "Load more".
const _serverSkipPages = 15;

/// With a date range, how many pages of a room's history newer than the
/// range to search through on their own in one pass, when the server
/// couldn't jump straight to the end of the range.
const _localSkipPages = 20;

/// One message that matched.
class SearchHit {
  final Event event;

  /// Where it came from: the server's index, or this device.
  final bool fromServer;

  const SearchHit(this.event, {required this.fromServer});

  Room get room => event.room;

  /// The message to jump to. An edit points at the message it changed.
  String get targetEventId => event.relationshipType == RelationshipTypes.edit
      ? event.relationshipEventId ?? event.eventId
      : event.eventId;
}

/// Searches messages for a [ResolvedSearch].
///
/// When this device keeps a copy of the message history ([HistoryIndex],
/// Settings › Search), that's searched: every room, encrypted or not, as
/// far back as it has been read. For rooms it hasn't finished reading yet,
/// the server searches unencrypted ones, and encrypted ones can be searched
/// the old way below on request ([loadMoreLocal]).
///
/// Without it, the server's index (`POST /search`) only covers rooms without
/// encryption, since the server can't read encrypted messages. So
/// encrypted rooms are searched here instead: what's stored on this device
/// first, then older history fetched and decrypted a page at a time.
/// Without keywords (only filters), every room is searched this way, as
/// the server needs a search term.
class MessageSearch extends ChangeNotifier {
  final Client client;
  final ResolvedSearch search;

  MessageSearch(this.client, this.search, {HistoryIndex? index})
    : index = index ?? HistoryIndex.usable {
    _start();
  }

  /// The on-device history copy, if there is one.
  final HistoryIndex? index;

  /// On-device index state.
  int _indexOffset = 0;
  bool _indexLoading = false;
  bool _indexDone = true;
  Object? indexError;

  /// Rooms in scope the index hasn't read to the start yet.
  List<Room> indexIncompleteRooms = const [];

  bool get usesIndex => index != null;

  final _hits = <String, SearchHit>{};
  List<SearchHit>? _sorted;

  /// Newest first.
  List<SearchHit> get hits => _sorted ??= _hits.values.toList()
    ..sort((a, b) => b.event.originServerTs.compareTo(a.event.originServerTs));

  bool _disposed = false;

  /// Server search state: keywords are needed, and with the on-device
  /// index only rooms it hasn't finished are asked about.
  bool get usesServer =>
      search.query.keywords.isNotEmpty && (_serverRooms?.isNotEmpty ?? true);

  /// Rooms to ask the server about, or null for all in scope.
  Set<String>? _serverRooms;
  String? _serverNextBatch;
  bool _serverLoading = false;
  bool _serverDone = false;
  int? serverCount;
  Object? serverError;

  /// On-device search state, per room: the token to continue from, or
  /// null once its whole history has been searched.
  final _localNext = <String, String?>{};
  final _localUntil = <String, DateTime?>{};
  late final List<Room> localRooms;
  int _localRunning = 0;
  int localSearched = 0;
  int _localPassTotal = 0;
  Object? localError;

  bool get serverLoading => _serverLoading;
  bool get canLoadMoreServer => usesServer && !_serverDone && !_serverLoading;
  bool get canLoadMoreIndex => usesIndex && !_indexDone && !_indexLoading;

  /// Loads the next page of whatever has more: the index, the server.
  void loadMore() {
    if (canLoadMoreIndex) _loadIndexPage();
    if (canLoadMoreServer) loadMoreServer();
  }

  bool get localLoading => _localRunning > 0;

  /// Rooms in this pass, for "Searching encrypted rooms 2 of 5".
  int get localPassTotal => _localPassTotal;
  int get localPassDone => localSearched;

  /// Encrypted rooms with older history still to search.
  List<Room> get localRoomsWithMore =>
      localRooms.where((r) => _localNext[r.id] != null).toList();

  /// How far back every encrypted room has been searched: the newest
  /// stopping point among rooms that still have older history.
  DateTime? get localSearchedBackTo {
    DateTime? limit;
    for (final r in localRoomsWithMore) {
      final t = _localUntil[r.id];
      if (t != null && (limit == null || t.isAfter(limit))) limit = t;
    }
    return limit;
  }

  bool get loading => _serverLoading || localLoading || _indexLoading;

  void _start() {
    final scope = search.roomIds;
    final rooms = searchableRooms(client)
        .where((r) => scope == null || scope.contains(r.id))
        .toList();
    final index = this.index;
    if (index != null) {
      indexIncompleteRooms = rooms
          .where((r) => !index.roomComplete(r.id))
          .toList();
      _serverRooms = indexIncompleteRooms
          .where((r) => !r.encrypted)
          .map((r) => r.id)
          .toSet();
      localRooms = indexIncompleteRooms.where((r) => r.encrypted).toList();
      // Not searched yet: "Search further back" starts them from the top.
      for (final r in localRooms) {
        _localNext[r.id] = '';
      }
      _indexDone = false;
      _loadIndexPage();
      if (usesServer) loadMoreServer();
      return;
    }
    localRooms = usesServer ? rooms.where((r) => r.encrypted).toList() : rooms;
    if (usesServer) loadMoreServer();
    _searchLocal(localRooms, firstPass: true);
  }

  Future<void> _loadIndexPage() async {
    final store = index?.store;
    if (store == null) {
      _indexDone = true;
      return;
    }
    _indexLoading = true;
    _notify();
    try {
      final scope = search.roomIds;
      final rows = await store.search(
        terms: search.query.terms,
        roomIds: scope,
        senders: search.senders,
        since: search.since,
        before: search.before,
        limit: _indexPageSize,
        offset: _indexOffset,
      );
      _indexOffset += rows.length;
      _indexDone = rows.length < _indexPageSize;
      for (final row in rows) {
        final room = client.getRoomById(row.roomId);
        if (room == null || room.membership != Membership.join) continue;
        if (scope != null && !scope.contains(room.id)) continue;
        final senders = search.senders;
        if (senders != null && !senders.contains(row.sender)) continue;
        _add(SearchHit(_eventOf(row, room), fromServer: false));
      }
    } catch (e, s) {
      Logs().w('Search index lookup failed', e, s);
      indexError = e;
      _indexDone = true;
    } finally {
      _indexLoading = false;
      _notify();
    }
  }

  /// The event to show: the newest edit if there is one (it points at the
  /// original, which is what opens), else the message itself.
  static Event _eventOf(IndexedMessage row, Room room) =>
      Event.fromJson(row.editJson ?? row.json, room);

  /// Fetches the next page of server results. With a date range, keeps
  /// going while pages hold only messages newer than the range, since the
  /// server can't filter by date itself.
  Future<void> loadMoreServer() async {
    if (!canLoadMoreServer) return;
    _serverLoading = true;
    _notify();
    try {
      for (var page = 0; page < _serverSkipPages && !_disposed; page++) {
        final newest = await _loadServerPage();
        if (_serverDone) break;
        // Results come newest first: once a page reaches into the range,
        // the next pages wait for scrolling or "Load more".
        final before = search.before;
        if (before == null || newest == null || newest.isBefore(before)) {
          break;
        }
      }
    } catch (e, s) {
      Logs().w('Server search failed', e, s);
      serverError = e;
      _serverDone = true;
    } finally {
      _serverLoading = false;
      _notify();
    }
  }

  /// One page of server results. Returns when the oldest result on it was
  /// sent, or null for an empty page.
  Future<DateTime?> _loadServerPage() async {
    final scope = search.roomIds;
    final resp = await client.search(
      Categories(
        roomEvents: RoomEventsCriteria(
          searchTerm: search.query.keywords,
          orderBy: SearchOrder.recent,
          filter: SearchFilter(
            rooms: (_serverRooms ?? scope)?.toList(),
            senders: search.senders?.toList(),
            limit: _serverPageSize,
          ),
        ),
      ),
      nextBatch: _serverNextBatch,
    );
    final events = resp.searchCategories.roomEvents;
    // The count covers every date, so it means nothing with a range.
    if (!search.hasDateRange) serverCount = events?.count ?? serverCount;
    DateTime? oldest;
    for (final r in events?.results ?? const <Result>[]) {
      final raw = r.result;
      if (raw == null) continue;
      if (oldest == null || raw.originServerTs.isBefore(oldest)) {
        oldest = raw.originServerTs;
      }
      final room = client.getRoomById(raw.roomId ?? '');
      if (room == null) continue;
      final event = Event.fromMatrixEvent(raw, room);
      if (_accept(event)) _add(SearchHit(event, fromServer: true));
    }
    _serverNextBatch = events?.nextBatch;
    _serverDone = _serverNextBatch == null;
    // Everything after this is older than the range.
    final since = search.since;
    if (since != null && oldest != null && oldest.isBefore(since)) {
      _serverDone = true;
    }
    return oldest;
  }

  /// Searches further back in encrypted rooms that have more history.
  void loadMoreLocal() {
    if (localLoading) return;
    _searchLocal(localRoomsWithMore, firstPass: false);
  }

  Future<void> _searchLocal(List<Room> rooms, {required bool firstPass}) async {
    if (rooms.isEmpty) return;
    localSearched = 0;
    _localPassTotal = rooms.length;
    final queue = [...rooms];
    Future<void> worker() async {
      while (queue.isNotEmpty && !_disposed) {
        final room = queue.removeAt(0);
        await _searchRoom(room, firstPass: firstPass);
        localSearched++;
        _notify();
      }
    }

    _localRunning++;
    _notify();
    try {
      await Future.wait([for (var i = 0; i < _localConcurrency; i++) worker()]);
    } finally {
      _localRunning--;
      _notify();
    }
  }

  Future<void> _searchRoom(Room room, {required bool firstPass}) async {
    try {
      // '' marks a room not searched yet (see [_start]).
      final fresh = firstPass || _localNext[room.id] == '';
      var next = fresh ? null : _localNext[room.id];
      final before = search.before;
      // With an end date in the past, start from there instead of reading
      // all the newer history first.
      if (fresh && before != null && before.isBefore(DateTime.now())) {
        next = await _tokenBefore(room, before);
      }
      for (var page = 0; page < _localSkipPages && !_disposed; page++) {
        final result = await room.searchEvents(
          searchFunc: _matchesLocally,
          nextBatch: next,
          limit: _localPageSize,
        );
        next = result.nextBatch;
        final until = result.searchedUntil;
        _localNext[room.id] = next;
        _localUntil[room.id] = until;
        for (final e in result.events) {
          _add(SearchHit(e, fromServer: false));
        }
        // Older than the start date: nothing more to find here.
        final since = search.since;
        if (since != null && until != null && until.isBefore(since)) {
          _localNext[room.id] = null;
          break;
        }
        // Keep going only while everything searched is newer than the
        // range, so a pass always reaches into it.
        if (next == null ||
            before == null ||
            until == null ||
            until.isBefore(before)) {
          break;
        }
        _notify();
      }
    } catch (e, s) {
      Logs().w('Could not search ${room.id} on this device', e, s);
      localError = e;
      _localNext[room.id] = null;
    }
  }

  /// A token to read [room]'s history backwards from [time], using the
  /// server's jump-to-date (`timestamp_to_event`, Matrix 1.6). Null if the
  /// server can't, so the search starts from the newest messages.
  Future<String?> _tokenBefore(Room room, DateTime time) async {
    try {
      final found = await client.request(
        RequestType.GET,
        '/client/v1/rooms/${Uri.encodeComponent(room.id)}/timestamp_to_event',
        query: {'ts': '${time.millisecondsSinceEpoch}', 'dir': 'b'},
      );
      final eventId = found['event_id'];
      if (eventId is! String) return null;
      // The context's `end` token reads backwards from just after the
      // event, so the event itself is searched too.
      final context = await client.getEventContext(room.id, eventId, limit: 0);
      return context.end;
    } catch (e) {
      Logs().v('No jump to date in ${room.id}, searching from the newest', e);
      return null;
    }
  }

  /// Messages worth showing: text and media, not reactions or state.
  bool _accept(Event e) {
    if (e.type != EventTypes.Message && e.type != EventTypes.Sticker) {
      return false;
    }
    if (e.redacted) return false;
    if (!search.inRange(e.originServerTs)) return false;
    final senders = search.senders;
    return senders == null || senders.contains(e.senderId);
  }

  bool _matchesLocally(Event e) {
    if (!_accept(e)) return false;
    final terms = search.query.terms;
    if (terms.isEmpty) return true;
    final text = searchableText(e).toLowerCase();
    return terms.every(text.contains);
  }

  void _add(SearchHit hit) {
    final key = hit.targetEventId;
    final existing = _hits[key];
    // Prefer the original message over an edit of it, and the newest edit
    // over older ones.
    if (existing != null) {
      final keepExisting =
          existing.event.relationshipType != RelationshipTypes.edit ||
          (hit.event.relationshipType == RelationshipTypes.edit &&
              existing.event.originServerTs.isAfter(hit.event.originServerTs));
      if (keepExisting) return;
    }
    _hits[key] = hit;
    _sorted = null;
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
