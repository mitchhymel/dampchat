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
}
