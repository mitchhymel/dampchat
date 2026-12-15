import 'package:matrix/matrix.dart';

import '../home/spaces.dart';
import 'search_query.dart';

/// Rooms that can be searched: joined, and not spaces.
List<Room> searchableRooms(Client client) => client.rooms
    .where((r) => r.membership == Membership.join && !r.isSpace)
    .toList();

/// A filter from the query, matched to rooms or people.
class ResolvedFilter {
  final SearchFilterToken token;

  /// What the chip shows, e.g. the room's name.
  final String label;

  /// Room IDs for `in:`, user IDs for `from:`. Empty when nothing matched.
  /// For `since:` / `until:`, empty when the date couldn't be read.
  final Set<String> ids;

  /// The day a `since:` / `until:` filter names (local midnight).
  final DateTime? date;

  /// Why nothing matched, or which of several matches was picked.
  final String? problem;

  const ResolvedFilter(
    this.token,
    this.label,
    this.ids, {
    this.problem,
    this.date,
  });

  bool get matched => token.key.isDate ? date != null : ids.isNotEmpty;
}

/// The query's filters, resolved, ready to search with.
class ResolvedSearch {
  final ParsedSearchQuery query;
  final List<ResolvedFilter> filters;

  const ResolvedSearch(this.query, this.filters);

  /// Rooms to search, or null for all of them.
  Set<String>? get roomIds => _union(SearchFilterKey.inRoom);

  /// Senders to keep, or null for anyone.
  Set<String>? get senders => _union(SearchFilterKey.from);

  /// Earliest time a message may be from (start of the `since:` day), or
  /// null for no limit. With several, the latest one wins.
  DateTime? get since => _latest(SearchFilterKey.since);

  /// The `until:` day, or null for no limit. With several, the earliest.
  DateTime? get untilDay {
    DateTime? day;
    for (final f in filters) {
      final d = f.date;
      if (f.token.key != SearchFilterKey.until || d == null) continue;
      if (day == null || d.isBefore(day)) day = d;
    }
    return day;
  }

  /// First moment after the range: midnight at the end of the `until:` day.
  DateTime? get before {
    final d = untilDay;
    return d == null ? null : DateTime(d.year, d.month, d.day + 1);
  }

  bool get hasDateRange => since != null || untilDay != null;

  /// Whether a message sent at [time] is inside the date range.
  bool inRange(DateTime time) {
    final s = since;
    final b = before;
    if (s != null && time.isBefore(s)) return false;
    if (b != null && !time.isBefore(b)) return false;
    return true;
  }

  DateTime? _latest(SearchFilterKey key) {
    DateTime? day;
    for (final f in filters) {
      final d = f.date;
      if (f.token.key != key || d == null) continue;
      if (day == null || d.isAfter(day)) day = d;
    }
    return day;
  }

  Set<String>? _union(SearchFilterKey key) {
    final matching = filters.where((f) => f.token.key == key).toList();
    if (matching.isEmpty) return null;
    return {for (final f in matching) ...f.ids};
  }

  /// A filter that matched nothing would quietly widen the search, so the
  /// search waits until it's fixed.
  List<ResolvedFilter> get unmatched =>
      filters.where((f) => !f.matched).toList();

  /// Why the date range can't be searched (start after end), if so.
  String? get rangeProblem {
    final s = since;
    final u = untilDay;
    if (s == null || u == null || !s.isAfter(u)) return null;
    return 'The start date is after the end date';
  }
}

ResolvedSearch resolveSearch(Client client, String text) {
  final query = parseSearchQuery(text);
  final filters = [
    for (final f in query.filters)
      switch (f.key) {
        SearchFilterKey.inRoom => _resolveRoom(client, f),
        SearchFilterKey.from => _resolveUser(client, f),
        SearchFilterKey.since || SearchFilterKey.until => _resolveDate(f),
      },
  ];
  return ResolvedSearch(query, filters);
}

ResolvedFilter _resolveDate(SearchFilterToken f) {
  final date = parseSearchDate(f.value);
  if (date == null) {
    return ResolvedFilter(
      f,
      f.value,
      const {},
      problem: '"${f.value}" is not a date. Write it as YYYY-MM-DD',
    );
  }
  return ResolvedFilter(f, formatSearchDate(date), const {}, date: date);
}

/// Rooms and spaces an `in:` value can name, best match first.
List<Room> matchRooms(Client client, String value) {
  final v = value.trim().toLowerCase();
  final rooms = client.rooms
      .where((r) => r.membership == Membership.join)
      .toList();
  if (v.isEmpty) return rooms;
  if (v.startsWith('!')) {
    return rooms.where((r) => r.id.toLowerCase() == v).toList();
  }
  if (v.startsWith('#')) {
    return rooms
        .where(
          (r) =>
              r.canonicalAlias.toLowerCase() == v ||
              _altAliases(r).any((a) => a.toLowerCase() == v),
        )
        .toList();
  }
  final exact = rooms
      .where((r) => r.getLocalizedDisplayname().toLowerCase() == v)
      .toList();
  if (exact.isNotEmpty) return exact;
  return rooms
      .where((r) => r.getLocalizedDisplayname().toLowerCase().contains(v))
      .toList();
}

List<String> _altAliases(Room room) {
  final alt = room
      .getState(EventTypes.RoomCanonicalAlias)
      ?.content
      .tryGetList<String>('alt_aliases');
  return alt ?? const [];
}

ResolvedFilter _resolveRoom(Client client, SearchFilterToken f) {
  final matches = matchRooms(client, f.value);
  if (matches.isEmpty) {
    return ResolvedFilter(
      f,
      f.value,
      const {},
      problem: 'No room called "${f.value}"',
    );
  }
  final room = matches.first;
  final ids = room.isSpace
      ? client.roomsInSpaceTree(room).map((r) => r.id).toSet()
      : {room.id};
  final name = room.getLocalizedDisplayname();
  return ResolvedFilter(
    f,
    room.isSpace ? '$name (space)' : name,
    ids,
    problem: matches.length > 1
        ? '${matches.length} rooms match, using $name'
        : room.isSpace && ids.isEmpty
        ? 'No joined rooms in $name'
        : null,
  );
}

/// The value to write after `in:` so it finds exactly [room]: its name if
/// that's unique, else its address, else its ID.
String roomFilterValue(Client client, Room room) {
  final name = room.getLocalizedDisplayname();
  final sameName = client.rooms.where(
    (r) =>
        r.membership == Membership.join &&
        r.getLocalizedDisplayname().toLowerCase() == name.toLowerCase(),
  );
  if (name.isNotEmpty && !name.contains('"') && sameName.length == 1) {
    return name;
  }
  if (room.canonicalAlias.isNotEmpty) return room.canonicalAlias;
  return room.id;
}

/// People a `from:` value can name: members of joined rooms, best match
/// first. "me" is the signed-in user.
List<User> matchUsers(Client client, String value, {int limit = 50}) {
  final v = value.trim().toLowerCase();
  final byId = <String, User>{};
  for (final room in searchableRooms(client)) {
    for (final u in room.getParticipants(const [
      Membership.join,
      Membership.leave,
      Membership.invite,
    ])) {
      byId.putIfAbsent(u.id, () => u);
    }
  }
  final users = byId.values.toList();
  if (v.isEmpty) {
    return (users..sort(_byName)).take(limit).toList();
  }
  if (v == 'me') {
    final me = byId[client.userID];
    return me == null ? const [] : [me];
  }
  if (v.startsWith('@') && v.contains(':')) {
    final exact = users.where((u) => u.id.toLowerCase() == v).toList();
    if (exact.isNotEmpty) return exact;
  }
  int score(User u) {
    final name = (u.displayName ?? '').toLowerCase();
    final id = u.id.toLowerCase();
    if (name == v || id == v) return 0;
    if (name.startsWith(v) || id.startsWith('@$v') || id.startsWith(v)) {
      return 1;
    }
    if (name.contains(v) || id.contains(v)) return 2;
    return 99;
  }

  final scored = users.where((u) => score(u) < 99).toList()
    ..sort((a, b) {
      final s = score(a).compareTo(score(b));
      return s != 0 ? s : _byName(a, b);
    });
  return scored.take(limit).toList();
}

int _byName(User a, User b) => a.calcDisplayname().toLowerCase().compareTo(
  b.calcDisplayname().toLowerCase(),
);

ResolvedFilter _resolveUser(Client client, SearchFilterToken f) {
  final v = f.value.trim();
  final matches = matchUsers(client, v);
  if (matches.isEmpty) {
    // A full user ID still works for someone we share no room with now.
    if (v.startsWith('@') && v.contains(':')) {
      return ResolvedFilter(f, v, {v});
    }
    return ResolvedFilter(f, v, const {}, problem: 'No one called "$v"');
  }
  final user = matches.first;
  // Several people may share a display name: search them all.
  final sameName = v.startsWith('@') || v.toLowerCase() == 'me'
      ? [user]
      : matches
            .where(
              (u) =>
                  u.calcDisplayname().toLowerCase() ==
                  user.calcDisplayname().toLowerCase(),
            )
            .toList();
  final label = v.toLowerCase() == 'me' ? 'Me' : user.calcDisplayname();
  return ResolvedFilter(
    f,
    label,
    {for (final u in sameName) u.id},
    problem: sameName.length > 1
        ? '${sameName.length} people are called $label'
        : null,
  );
}

/// The value to write after `from:` for [user]: their user ID, which is
/// unique and needs no quotes.
String userFilterValue(User user) => user.id;
