import 'settings_registry.dart';

/// A [SettingEntry] that matched a search, best first.
class SettingMatch {
  final SettingEntry entry;
  final double score;

  const SettingMatch(this.entry, this.score);
}

/// Finds settings for [query] by title, description, heading, section and
/// keywords. Every word typed has to match something (as a whole word, the
/// start of one, part of one, or with one typo), so "dark" finds the theme
/// mode, "font" finds text size and font, and "ding" finds the sound.
///
/// [sectionTitles] maps section ids to their names, so "privacy" also finds
/// everything in Privacy.
List<SettingMatch> searchSettings(
  String query, {
  Iterable<SettingEntry>? entries,
  Map<String, String> sectionTitles = const {},
}) {
  final terms = _words(query);
  if (terms.isEmpty) return const [];
  final phrase = terms.join(' ');
  final results = <SettingMatch>[];
  var order = 0;
  final positions = <SettingEntry, int>{};
  for (final entry in entries ?? settingEntries) {
    positions[entry] = order++;
    if (!entry.isAvailable) continue;
    final title = _words(entry.title);
    final keywords = [for (final k in entry.keywords) _words(k)];
    final keywordWords = keywords.expand((k) => k).toList();
    final group = _words(entry.group ?? '');
    final section = _words(sectionTitles[entry.section] ?? '');
    final description = _words(entry.description);

    var total = 0.0;
    var missed = false;
    for (final term in terms) {
      final best = [
        _wordScore(term, title, exact: 10, prefix: 8, fuzzy: 4, inner: 3),
        _wordScore(term, keywordWords, exact: 9, prefix: 6, fuzzy: 3, inner: 2),
        _wordScore(term, group, exact: 4, prefix: 3.5, fuzzy: 1.5),
        _wordScore(term, section, exact: 5, prefix: 4, fuzzy: 1),
        _wordScore(term, description, exact: 4, prefix: 3, fuzzy: 1),
      ].reduce((a, b) => a > b ? a : b);
      if (best == 0) {
        missed = true;
        break;
      }
      total += best;
    }
    if (missed) continue;
    // The whole query as typed: a phrase in the title, or a whole keyword.
    final titleText = title.join(' ');
    if (titleText == phrase) {
      total += 10;
    } else if (terms.length > 1 && titleText.contains(phrase)) {
      total += 6;
    }
    if (keywords.any((k) => k.join(' ') == phrase)) total += 5;
    results.add(SettingMatch(entry, total));
  }
  results.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0
        ? byScore
        : positions[a.entry]!.compareTo(positions[b.entry]!);
  });
  // Typo and part-of-a-word matches far below the best one are noise
  // ("ding" inside "padding").
  if (results.isEmpty) return results;
  final cutoff = results.first.score * 0.35;
  return [
    for (final r in results)
      if (r.score >= cutoff) r,
  ];
}

/// Lower case words without punctuation (except @), plurals made singular.
List<String> _words(String text) => [
  for (final w in text.toLowerCase().split(RegExp(r'[^a-z0-9@]+')))
    if (w.isNotEmpty) _singular(w),
];

String _singular(String w) =>
    w.length > 3 && w.endsWith('s') && !w.endsWith('ss')
    ? w.substring(0, w.length - 1)
    : w;

double _wordScore(
  String term,
  List<String> words, {
  required double exact,
  required double prefix,
  required double fuzzy,
  double inner = 0,
}) {
  var best = 0.0;
  for (final w in words) {
    double s;
    if (w == term) {
      s = exact;
    } else if (term.length >= 2 && w.startsWith(term)) {
      s = prefix;
    } else if (inner > 0 && term.length >= 3 && w.contains(term)) {
      s = inner;
    } else if (term.length >= 4 &&
        w.length >= 4 &&
        _within(term, w, term.length >= 8 ? 2 : 1)) {
      s = fuzzy;
    } else {
      continue;
    }
    if (s > best) best = s;
  }
  return best;
}

/// Whether [a] and [b] are at most [max] edits apart (Damerau-Levenshtein,
/// adjacent swaps count as one). Also true when [a] is that close to the
/// start of [b], so a typo while still typing a long word still matches.
bool _within(String a, String b, int max) {
  if ((a.length - b.length).abs() > max && b.length < a.length) {
    return false;
  }
  // Rows of the edit distance table; the last column of every row past
  // a.length is "a against a prefix of b".
  final n = a.length, m = b.length;
  var prev2 = List<int>.filled(m + 1, 0);
  var prev = List<int>.generate(m + 1, (j) => j);
  for (var i = 1; i <= n; i++) {
    final cur = List<int>.filled(m + 1, 0)..[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= m; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var v = [
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1) &&
          prev2[j - 2] + 1 < v) {
        v = prev2[j - 2] + 1;
      }
      cur[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > max) return false;
    prev2 = prev;
    prev = cur;
  }
  // Whole word, or a prefix of it at least as long as what was typed.
  for (var j = n - max < 1 ? 1 : n - max; j <= m; j++) {
    if (prev[j] <= max && (j == m || j >= n)) return true;
  }
  return false;
}
