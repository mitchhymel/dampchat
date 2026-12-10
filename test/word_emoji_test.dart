import 'package:dampchat/emotes/word_emoji.dart';
import 'package:dampchat/messages/emoji_picker.dart';
import 'package:flutter_test/flutter_test.dart';

String? word(String text, [int? cursor]) =>
    wordBeforeCursor(text, cursor ?? text.length)?.word;

void main() {
  test('only a word of 3+ letters ending at the cursor', () {
    expect(word('pizz'), 'pizz');
    expect(word('I want pizz'), 'pizz');
    expect(word('line\nthumb'), 'thumb');
    expect(word('hi'), isNull);
    expect(word('pizza '), isNull);
    expect(word('pizza', 3), isNull, reason: 'cursor mid-word');
    expect(word('https://pizza'), isNull);
    expect(word(':pizz'), isNull, reason: 'colon queries are handled apart');
    expect(word('@pizz'), isNull);
    expect(word('123'), isNull);
    expect(word('x' * 60), isNull);
  });

  test('prefix matches, exact first, custom before unicode', () {
    final pizza = matchWordEmoji('pizz', const []);
    expect(pizza.first.key, '🍕');

    final cat = matchWordEmoji('cat', const []);
    expect(cat.first.key, '🐱', reason: 'exact name "cat" first');

    const blob = PickerItem(
      key: 'mxc://x/cat',
      label: ':catjam:',
      shortcode: 'catjam',
      image: null,
    );
    expect(matchWordEmoji('Cat', const [blob]).first.key, 'mxc://x/cat');
  });

  test('common words stay quiet', () {
    for (final w in ['the', 'and', 'you', 'that', 'with', 'have', 'this']) {
      expect(matchWordEmoji(w, const []), isEmpty, reason: w);
    }
  });

  test('lookup is cheap enough to run on every keystroke', () {
    warmWordEmojiIndex();
    final words = ['pizz', 'thu', 'hap', 'the', 'and', 'cat', 'sm', 'heart'];
    final sw = Stopwatch()..start();
    const rounds = 2000;
    for (var i = 0; i < rounds; i++) {
      for (final w in words) {
        wordBeforeCursor('some message text $w', 18 + w.length);
        matchWordEmoji(w, const []);
      }
    }
    final perLookupUs = sw.elapsedMicroseconds / (rounds * words.length);
    // ignore: avoid_print
    print('word emoji lookup: ${perLookupUs.toStringAsFixed(1)} µs each');
    expect(perLookupUs, lessThan(500));
  });
}
