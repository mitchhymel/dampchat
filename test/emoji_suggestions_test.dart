import 'package:dampchat/messages/emoji_picker.dart';
import 'package:dampchat/widgets/emoji_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final unicode = [for (final s in unicodeSections()) ...s.items];
  final custom = [
    PickerItem(
      key: 'mxc://x/party',
      label: ':party_parrot:',
      image: Uri.parse('mxc://x/party'),
      shortcode: 'party_parrot',
      insert: ':party_parrot:',
      search: 'party parrot',
    ),
    PickerItem(
      key: 'mxc://x/blob',
      label: ':blobwave:',
      image: Uri.parse('mxc://x/blob'),
      shortcode: 'blobwave',
      insert: ':blobwave:',
      search: 'blobwave',
    ),
  ];

  List<String> keys(String q, {List<String> frequent = const []}) => [
    for (final i in matchEmoji(
      q,
      custom: custom,
      unicode: unicode,
      frequent: frequent,
    ))
      i.key,
  ];

  test('empty query lists frequently used, then custom emoji', () {
    final got = keys('', frequent: ['🎉', '👍']);
    expect(got.take(4), ['🎉', '👍', 'mxc://x/party', 'mxc://x/blob']);
  });

  test('frequent emoji without the variation selector still match', () {
    expect(keys('', frequent: ['❤']).first, '❤️');
  });

  test('filters by shortcode prefix, then word, then substring', () {
    final party = keys('part');
    expect(party.first, 'mxc://x/party');
    expect(party, contains('🎉'));
    // A word of the name ("thumb" finds 👍).
    expect(keys('thumb'), contains('👍'));
    expect(keys('zzzzqq'), isEmpty);
  });

  test('exact shortcode first, frequently used first within a tier', () {
    expect(keys('+1').first, '👍');
    final smile = keys('smil');
    final used = smile[3];
    expect(keys('smil', frequent: [used]).first, used);
  });
}
