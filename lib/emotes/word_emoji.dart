import 'package:unicode_emojis/unicode_emojis.dart' as ue;

import '../messages/emoji_picker.dart';

/// Emoji suggestions for a plain word being typed (no leading `:`), so
/// typing "pizz" offers 🍕 without starting with a colon.
///
/// This runs on every keystroke, so it is built to cost almost nothing:
/// the Unicode shortcodes are sorted once into a list and each lookup is a
/// binary search for the word's prefix (about 11 steps over ~4,000 names),
/// then a short walk over the names that share it. Custom emoji (image
/// packs, usually tens to a few hundred) are a plain prefix scan.

/// Words shorter than this never get suggestions, so "ok", "hi" and the
/// like don't pop the row up all the time.
const wordEmojiMinLength = 3;

/// Everyday words that happen to start an emoji name ("the" starts
/// "thermometer", "for" starts "fork_and_knife"). Typed on their own they
/// get no suggestions, so ordinary sentences don't keep popping the row up.
const _quietWords = {
  'the',
  'they',
  'them',
  'then',
  'there',
  'these',
  'this',
  'that',
  'for',
  'from',
  'not',
  'but',
  'can',
  'cant',
  'was',
  'all',
  'and',
  'any',
  'are',
  'her',
  'his',
  'him',
  'one',
  'our',
  'out',
  'get',
  'got',
  'new',
  'now',
  'had',
  'has',
  'see',
  'way',
  'who',
  'did',
  'its',
  'let',
  'say',
  'she',
  'too',
  'use',
  'how',
  'may',
  'yes',
  'yet',
  'put',
  'why',
  'try',
  'own',
  'off',
  'tho',
  'like',
  'just',
  'some',
  'what',
  'when',
  'will',
  'would',
  'could',
  'should',
  'about',
  'into',
  'over',
  'back',
  'also',
  'well',
  'even',
  'most',
  'make',
  'know',
  'take',
  'come',
  'good',
  'very',
  'want',
  'look',
  'only',
  'man',
  'men',
  'day',
  'old',
  'two',
};

/// Most suggestions shown in the row.
const _maxSuggestions = 20;

/// Lower-case Unicode shortcode and the emoji it names, sorted by name.
typedef _Entry = ({String name, PickerItem item});

List<_Entry>? _index;

List<_Entry> _unicodeIndex() => _index ??= () {
  final byEmoji = {
    for (final s in unicodeSections())
      for (final i in s.items) i.key: i,
  };
  final entries = <_Entry>[];
  for (final e in ue.UnicodeEmojis.allEmojis) {
    final item = byEmoji[e.emoji];
    if (item == null) continue; // Too new for the bundled font, or obsolete.
    for (final n in {e.shortName, ...e.shortNames}) {
      entries.add((name: n.toLowerCase(), item: item));
    }
  }
  entries.sort((a, b) => a.name.compareTo(b.name));
  return entries;
}();

/// Builds the Unicode index ahead of the first keystroke.
void warmWordEmojiIndex() => _unicodeIndex();

/// The word ending at [cursor] in [text] when it could be an emoji name:
/// at least [wordEmojiMinLength] letters, digits, `_`, `-` or `+`, starting
/// with a letter, at the start of the text or after a space, and with the
/// cursor at its end (not in the middle of a word). Scans backwards from
/// the cursor only, so long messages cost the same as short ones.
({int start, String word})? wordBeforeCursor(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  if (cursor < text.length && _isWordChar(text.codeUnitAt(cursor))) {
    return null;
  }
  var start = cursor;
  while (start > 0 && _isWordChar(text.codeUnitAt(start - 1))) {
    start--;
    // Emoji names are short; a long run is a URL, a hash or similar.
    if (cursor - start > 40) return null;
  }
  if (cursor - start < wordEmojiMinLength) return null;
  if (start > 0 && !_isSpace(text.codeUnitAt(start - 1))) return null;
  if (!_isLetter(text.codeUnitAt(start))) return null;
  return (start: start, word: text.substring(start, cursor));
}

bool _isLetter(int c) => (c >= 0x61 && c <= 0x7a) || (c >= 0x41 && c <= 0x5a);

bool _isWordChar(int c) =>
    _isLetter(c) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x5f || // _
    c == 0x2d || // -
    c == 0x2b; // +

bool _isSpace(int c) => c == 0x20 || c == 0x0a || c == 0x09 || c == 0xa0;

/// Emoji whose shortcode starts with [word]: custom emoji (from [custom])
/// first, then Unicode emoji, each with an exact match first and then
/// shorter names before longer ones.
List<PickerItem> matchWordEmoji(String word, Iterable<PickerItem> custom) {
  final q = word.toLowerCase();
  if (_quietWords.contains(q)) return const [];
  final seen = <String>{};

  final customHits = <({String name, PickerItem item})>[
    for (final i in custom)
      if ((i.shortcode ?? i.label.replaceAll(':', '')).toLowerCase()
          case final name when name.startsWith(q))
        (name: name, item: i),
  ]..sort((a, b) => _rank(a.name, b.name, q));

  final index = _unicodeIndex();
  // First name >= q; every name starting with q follows it.
  var lo = 0, hi = index.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (index[mid].name.compareTo(q) < 0) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final unicodeHits = <_Entry>[];
  for (var i = lo; i < index.length && index[i].name.startsWith(q); i++) {
    unicodeHits.add(index[i]);
  }
  unicodeHits.sort((a, b) => _rank(a.name, b.name, q));

  return [
    for (final h in [...customHits, ...unicodeHits])
      if (seen.add(h.item.key)) h.item,
  ].take(_maxSuggestions).toList();
}

int _rank(String a, String b, String q) {
  if ((a == q) != (b == q)) return a == q ? -1 : 1;
  final byLength = a.length.compareTo(b.length);
  return byLength != 0 ? byLength : a.compareTo(b);
}
