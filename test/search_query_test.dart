import 'package:dampchat/search/search_filters.dart';
import 'package:dampchat/search/search_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseSearchQuery', () {
    test('keywords only', () {
      final q = parseSearchQuery('  hello   world ');
      expect(q.keywords, 'hello world');
      expect(q.filters, isEmpty);
      expect(q.terms, ['hello', 'world']);
    });

    test('filters are pulled out of the keywords', () {
      final q = parseSearchQuery('lunch in:General from:@bob:example.org');
      expect(q.keywords, 'lunch');
      expect(q.valuesFor(SearchFilterKey.inRoom), ['General']);
      expect(q.valuesFor(SearchFilterKey.from), ['@bob:example.org']);
    });

    test('quoted values and keys in any case', () {
      final q = parseSearchQuery('IN:"Book club" pizza From:alex');
      expect(q.keywords, 'pizza');
      expect(q.valuesFor(SearchFilterKey.inRoom), ['Book club']);
      expect(q.valuesFor(SearchFilterKey.from), ['alex']);
    });

    test('token positions cover the whole filter', () {
      const text = 'a in:"Book club" b';
      final f = parseSearchQuery(text).filters.single;
      expect(text.substring(f.start, f.end), 'in:"Book club"');
    });

    test('an empty filter is ignored', () {
      final q = parseSearchQuery('hi in:');
      expect(q.keywords, 'hi');
      expect(q.filters, isEmpty);
    });

    test('in: inside a word is a keyword', () {
      final q = parseSearchQuery('login:yes');
      expect(q.keywords, 'login:yes');
      expect(q.filters, isEmpty);
    });

    test('quoted phrases stay whole as terms', () {
      expect(parseSearchQuery('"Good Morning" all').terms, [
        'good morning',
        'all',
      ]);
    });
  });

  test('formatFilterToken quotes values with spaces', () {
    expect(formatFilterToken(SearchFilterKey.inRoom, 'General'), 'in:General');
    expect(
      formatFilterToken(SearchFilterKey.inRoom, 'Book club'),
      'in:"Book club"',
    );
    final back = parseSearchQuery(
      formatFilterToken(SearchFilterKey.inRoom, 'Book club'),
    );
    expect(back.valuesFor(SearchFilterKey.inRoom), ['Book club']);
  });

  group('activeFilterAt', () {
    test('while typing a bare value', () {
      final a = activeFilterAt('cats from:al', 12)!;
      expect(a.key, SearchFilterKey.from);
      expect(a.partial, 'al');
      expect(a.start, 5);
    });

    test('right after the colon', () {
      final a = activeFilterAt('in:', 3)!;
      expect(a.key, SearchFilterKey.inRoom);
      expect(a.partial, '');
    });

    test('inside an open quote', () {
      final a = activeFilterAt('in:"Book c', 10)!;
      expect(a.partial, 'Book c');
    });

    test('not once the value is finished', () {
      expect(activeFilterAt('in:General ', 11), isNull);
      expect(activeFilterAt('in:"Book club"', 14), isNull);
      expect(activeFilterAt('hello', 5), isNull);
    });
  });

  test('replaceRange swaps the token and adds a space', () {
    final (text, cursor) = replaceRange('x from:al y', 2, 9, 'from:@al:a');
    expect(text, 'x from:@al:a y');
    expect(cursor, 13);
  });

  test('removeFilter tidies spaces', () {
    const text = 'lunch in:General today';
    final f = parseSearchQuery(text).filters.single;
    expect(removeFilter(text, f), 'lunch today');
    const only = 'in:General ';
    expect(removeFilter(only, parseSearchQuery(only).filters.single), '');
  });

  group('date filters', () {
    test('since: and until: are parsed as filters', () {
      final q = parseSearchQuery('lunch since:2026-12-01 until:2026-12-14');
      expect(q.keywords, 'lunch');
      expect(q.valuesFor(SearchFilterKey.since), ['2026-12-01']);
      expect(q.valuesFor(SearchFilterKey.until), ['2026-12-14']);
      expect(SearchFilterKey.since.isDate, isTrue);
      expect(SearchFilterKey.inRoom.isDate, isFalse);
    });

    test('parseSearchDate reads YYYY-MM-DD and rejects the rest', () {
      expect(parseSearchDate('2026-12-01'), DateTime(2026, 12, 1));
      expect(parseSearchDate('2026-2-3'), DateTime(2026, 2, 3));
      expect(parseSearchDate('2026-02-31'), isNull);
      expect(parseSearchDate('2026-13-01'), isNull);
      expect(parseSearchDate('yesterday'), isNull);
      expect(parseSearchDate(''), isNull);
    });

    test('formatSearchDate pads', () {
      expect(formatSearchDate(DateTime(2026, 2, 3)), '2026-02-03');
    });

    test('setDateRange replaces existing dates, keeps the rest', () {
      expect(
        setDateRange('cats', DateTime(2026, 1, 1), DateTime(2026, 1, 31)),
        'cats since:2026-01-01 until:2026-01-31 ',
      );
      expect(
        setDateRange(
          'since:2025-01-01 cats in:General until:2025-02-01 ',
          DateTime(2026, 1, 1),
          null,
        ),
        'cats in:General since:2026-01-01 ',
      );
      expect(setDateRange('', DateTime(2026, 1, 1), null), 'since:2026-01-01 ');
      expect(setDateRange('a since: ', null, null), 'a ');
    });

    test('activeFilterAt finds a half-typed date', () {
      final a = activeFilterAt('cats since:2026', 15)!;
      expect(a.key, SearchFilterKey.since);
      expect(a.partial, '2026');
    });

    ResolvedSearch resolved(String text) {
      final q = parseSearchQuery(text);
      return ResolvedSearch(q, [
        for (final f in q.filters)
          ResolvedFilter(f, f.value, const {}, date: parseSearchDate(f.value)),
      ]);
    }

    test('inRange includes both whole days', () {
      final r = resolved('since:2026-12-01 until:2026-12-14');
      expect(r.inRange(DateTime(2026, 11, 30, 23, 59)), isFalse);
      expect(r.inRange(DateTime(2026, 12, 1)), isTrue);
      expect(r.inRange(DateTime(2026, 12, 14, 23, 59)), isTrue);
      expect(r.inRange(DateTime(2026, 12, 15)), isFalse);
      expect(r.rangeProblem, isNull);
      expect(r.unmatched, isEmpty);
    });

    test('open-ended ranges and a backwards range', () {
      expect(resolved('since:2026-12-01').inRange(DateTime(2030)), isTrue);
      expect(resolved('until:2026-12-01').inRange(DateTime(2000)), isTrue);
      expect(
        resolved('since:2026-12-14 until:2026-12-01').rangeProblem,
        isNotNull,
      );
      expect(resolved('since:nope').unmatched, hasLength(1));
    });
  });
}
