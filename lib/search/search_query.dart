/// Parsing for the search box. Besides plain keywords, a query can hold
/// filters written as `key:value`:
///
/// * `in:<room>` limits the search to a room (or every room in a space).
/// * `from:<person>` limits it to messages that person sent.
/// * `since:<date>` and `until:<date>` limit it to messages sent between
///   those days, both included. Dates are written `YYYY-MM-DD`.
///
/// A value with spaces goes in quotes: `in:"Book club"`. Each filter can be
/// given more than once; results then match any of the values.
library;

/// The filter keys the search box understands.
enum SearchFilterKey {
  inRoom('in'),
  from('from'),
  since('since'),
  until('until');

  final String key;
  const SearchFilterKey(this.key);

  /// Whether the value is a date rather than a room or person.
  bool get isDate => this == since || this == until;

  static SearchFilterKey? parse(String key) {
    final lower = key.toLowerCase();
    for (final k in values) {
      if (k.key == lower) return k;
    }
    return null;
  }
}

/// One `key:value` filter in the query, with where it sits in the text.
class SearchFilterToken {
  final SearchFilterKey key;
  final String value;

  /// Character range of the whole token in the query, end exclusive.
  final int start;
  final int end;

  const SearchFilterToken(this.key, this.value, this.start, this.end);

  @override
  String toString() => formatFilterToken(key, value);
}

/// A query split into its keywords and its filters.
class ParsedSearchQuery {
  /// The query without its filters, spaces collapsed. What the server
  /// searches for.
  final String keywords;
  final List<SearchFilterToken> filters;

  const ParsedSearchQuery(this.keywords, this.filters);

  Iterable<String> valuesFor(SearchFilterKey key) =>
      filters.where((f) => f.key == key).map((f) => f.value);

  bool get isEmpty => keywords.isEmpty && filters.isEmpty;

  /// Words to match against message text on this device: quoted phrases
  /// stay whole, everything is lowercased.
  List<String> get terms => [
    for (final m in _termPattern.allMatches(keywords))
      (m.group(1) ?? m.group(2)!).toLowerCase(),
  ].where((t) => t.isNotEmpty).toList();
}

final _termPattern = RegExp(r'"([^"]*)"?|(\S+)');

/// `in:`, `from:`, `since:` or `until:` followed by a quoted value (closing quote optional while
/// typing) or a bare one. Must start the query or follow whitespace.
final _filterPattern = RegExp(
  r'(?<=^|\s)(in|from|since|until):(?:"([^"]*)"?|(\S*))',
  caseSensitive: false,
);

ParsedSearchQuery parseSearchQuery(String query) {
  final filters = <SearchFilterToken>[];
  final rest = StringBuffer();
  var last = 0;
  for (final m in _filterPattern.allMatches(query)) {
    final key = SearchFilterKey.parse(m.group(1)!)!;
    final value = (m.group(2) ?? m.group(3) ?? '').trim();
    rest.write(query.substring(last, m.start));
    rest.write(' ');
    last = m.end;
    if (value.isEmpty) continue;
    filters.add(SearchFilterToken(key, value, m.start, m.end));
  }
  rest.write(query.substring(last));
  final keywords = rest.toString().trim().replaceAll(RegExp(r'\s+'), ' ');
  return ParsedSearchQuery(keywords, filters);
}

/// Writes a filter the way the parser reads it back, quoting the value if
/// it has spaces or quotes.
String formatFilterToken(SearchFilterKey key, String value) {
  final needsQuotes = value.contains(RegExp(r'[\s"]')) || value.isEmpty;
  final v = needsQuotes ? '"${value.replaceAll('"', '')}"' : value;
  return '${key.key}:$v';
}

/// The filter the cursor is in while typing, e.g. `from:al|`, so the box
/// can suggest values for it.
class ActiveFilterInput {
  final SearchFilterKey key;

  /// What's typed after the colon so far, without quotes.
  final String partial;
  final int start;
  final int end;

  const ActiveFilterInput(this.key, this.partial, this.start, this.end);
}

/// Finds the filter token that [cursor] is inside or right after, if any.
ActiveFilterInput? activeFilterAt(String query, int cursor) {
  if (cursor < 0 || cursor > query.length) return null;
  for (final m in _filterPattern.allMatches(query)) {
    if (cursor < m.start + m.group(1)!.length + 1 || cursor > m.end) continue;
    // A closed quote, or a bare value followed by a space, is finished.
    final quoted = m.group(2) != null;
    final whole = m.group(0)!;
    final closed =
        quoted && whole.length > m.group(1)!.length + 2 && whole.endsWith('"');
    if (closed && cursor == m.end) continue;
    final key = SearchFilterKey.parse(m.group(1)!)!;
    return ActiveFilterInput(
      key,
      m.group(2) ?? m.group(3) ?? '',
      m.start,
      m.end,
    );
  }
  return null;
}

/// Replaces the text from [start] to [end] with [token] and a trailing
/// space. Returns the new query and where the cursor goes.
(String, int) replaceRange(String query, int start, int end, String token) {
  final before = query.substring(0, start);
  var after = query.substring(end);
  if (after.startsWith(' ')) after = after.substring(1);
  final text = '$before$token $after';
  return (text, before.length + token.length + 1);
}

/// Removes [token] from [query], tidying the spaces around it.
String removeFilter(String query, SearchFilterToken token) {
  final before = query.substring(0, token.start).trimRight();
  final after = query.substring(token.end).trimLeft();
  if (before.isEmpty) return after;
  if (after.isEmpty) return '$before ';
  return '$before $after';
}

/// Reads a `since:` / `until:` value: `YYYY-MM-DD` (month and day may be
/// one digit). Returns the local day it names, or null if it isn't a date.
DateTime? parseSearchDate(String value) {
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(value.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  final date = DateTime(y, mo, d);
  // DateTime rolls Feb 31 over into March; that's a typo, not a date.
  if (date.month != mo || date.day != d) return null;
  return date;
}

/// Writes [date] the way [parseSearchDate] reads it.
String formatSearchDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// [query] with its `since:` and `until:` filters replaced by [start] and
/// [end] (either can be null to leave that side open), added at the end.
String setDateRange(String query, DateTime? start, DateTime? end) {
  var text = query;
  // Every date token, half-typed ones too. Removed from the back so earlier
  // positions stay valid.
  final dates = [
    for (final m in _filterPattern.allMatches(text))
      if (SearchFilterKey.parse(m.group(1)!)!.isDate)
        SearchFilterToken(
          SearchFilterKey.parse(m.group(1)!)!,
          '',
          m.start,
          m.end,
        ),
  ].reversed;
  for (final f in dates) {
    text = removeFilter(text, f);
  }
  text = text.trimRight();
  final add = [
    if (start != null)
      formatFilterToken(SearchFilterKey.since, formatSearchDate(start)),
    if (end != null)
      formatFilterToken(SearchFilterKey.until, formatSearchDate(end)),
  ];
  if (add.isEmpty) return text.isEmpty ? '' : '$text ';
  return '${text.isEmpty ? '' : '$text '}${add.join(' ')} ';
}
