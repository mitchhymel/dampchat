import 'package:dampchat/media/gif_links.dart';
import 'package:flutter_test/flutter_test.dart';

String? direct(String link) => switch (gifSourceFor(link)) {
  DirectGif(:final uri) => uri.toString(),
  GifPage(:final page) => 'page:$page',
  null => null,
};

void main() {
  test('direct .gif and .gifv links', () {
    expect(
      direct('https://example.com/a/b.GIF'),
      'https://example.com/a/b.GIF',
    );
    expect(
      direct('https://i.imgur.com/abc.gifv'),
      'https://i.imgur.com/abc.gif',
    );
    expect(direct('https://example.com/a.png'), isNull);
    expect(direct('ftp://example.com/a.gif'), isNull);
  });

  test('giphy pages and media', () {
    expect(
      direct('https://giphy.com/gifs/funny-cat-JIX9t2j0ZTN9S'),
      'https://media.giphy.com/media/JIX9t2j0ZTN9S/giphy.gif',
    );
    expect(
      direct('https://giphy.com/embed/JIX9t2j0ZTN9S'),
      'https://media.giphy.com/media/JIX9t2j0ZTN9S/giphy.gif',
    );
    expect(
      direct('https://media4.giphy.com/media/v1.Y2lk/JIX9t2j0ZTN9S/giphy.webp'),
      'https://media4.giphy.com/media/v1.Y2lk/JIX9t2j0ZTN9S/giphy.gif',
    );
    expect(direct('https://giphy.com/explore/cats'), isNull);
  });

  test('tenor pages need a lookup', () {
    expect(
      direct('https://tenor.com/view/cat-gif-25817219'),
      'page:https://tenor.com/view/cat-gif-25817219',
    );
    expect(
      direct('https://media.tenor.com/x/cat.gif'),
      'https://media.tenor.com/x/cat.gif',
    );
  });

  test('finds GIF links in text', () {
    expect(gifLinksIn('lol https://x.com/a.gif and www.y.com/b.gif.'), [
      'https://x.com/a.gif',
      'https://www.y.com/b.gif',
    ]);
    expect(gifLinksIn('see https://x.com/page'), isEmpty);
  });
}
