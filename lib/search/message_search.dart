import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'search_filters.dart';

/// How many messages to pull from the server per encrypted room on each
/// pass of the on-device search.
const _localPageSize = 250;

/// Rooms searched on this device at once.
const _localConcurrency = 3;

/// Server results per page.
const _serverPageSize = 30;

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
/// The server's index (`POST /search`) only covers rooms without
/// encryption, since the server can't read encrypted messages. So
/// encrypted rooms are searched here instead: what's stored on this device
/// first, then older history fetched and decrypted a page at a time.
/// Without keywords (only filters), every room is searched this way, as
/// the server needs a search term.
class MessageSearch extends ChangeNotifier {
  final Client client;
  final ResolvedSearch search;

  MessageSearch(this.client, this.search) {
    _start();
  }

  final _hits = <String, SearchHit>{};
  List<SearchHit>? _sorted;

  /// Newest first.
  List<SearchHit> get hits => _sorted ??= _hits.values.toList()
    ..sort((a, b) => b.event.originServerTs.compareTo(a.event.originServerTs));

  bool _disposed = false;

  /// Server search state.
  bool get usesServer => search.query.keywords.isNotEmpty;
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

  bool get loading => _serverLoading || localLoading;

  void _start() {
    final scope = search.roomIds;
    final rooms = searchableRooms(client)
        .where((r) => scope == null || scope.contains(r.id))
        .toList();
    localRooms = usesServer ? rooms.where((r) => r.encrypted).toList() : rooms;
    if (usesServer) loadMoreServer();
    _searchLocal(localRooms, firstPass: true);
  }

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
            rooms: scope?.toList(),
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
      var next = firstPass ? null : _localNext[room.id];
      final before = search.before;
      // With an end date in the past, start from there instead of reading
      // all the newer history first.
      if (firstPass && before != null && before.isBefore(DateTime.now())) {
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
    final text = _searchableText(e).toLowerCase();
    return terms.every(text.contains);
  }

  static String _searchableText(Event e) {
    final content = e.content;
    final newContent = content.tryGetMap<String, Object?>('m.new_content');
    final body = newContent?.tryGet<String>('body') ?? e.body;
    final fileName = content.tryGet<String>('filename');
    return fileName == null ? body : '$body $fileName';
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
