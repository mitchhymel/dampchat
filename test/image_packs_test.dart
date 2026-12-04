import 'package:dampchat/emotes/image_packs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

void main() {
  test('shortcodes from file names follow the spec grammar', () {
    expect(shortcodeFrom('party parrot.gif'), 'party_parrot');
    expect(shortcodeFrom('blob.cat.png'), 'blob_cat');
    expect(shortcodeFrom('ünïcode!.png'), 'ncode');
    expect(shortcodeFrom('.png'), 'emote');
    expect(shortcodePattern.hasMatch(shortcodeFrom('x' * 300)), isTrue);
  });

  test('image usage overrides pack usage', () {
    final pack = PackRef(
      room: null,
      stateKey: '',
      source: PackSource.user,
      content: ImagePackContent.fromJson({
        'pack': {
          'usage': ['sticker'],
        },
        'images': {
          'a': {'url': 'mxc://x/a'},
          'b': {
            'url': 'mxc://x/b',
            'usage': ['emoticon'],
          },
        },
      }),
    );
    expect(pack.imagesFor(ImagePackUsage.emoticon).keys, ['b']);
    expect(pack.imagesFor(ImagePackUsage.sticker).keys, ['a']);
    expect(flatEmotePacks([pack]).values.single, {'b': 'mxc://x/b'});
  });
}
