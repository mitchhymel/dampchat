import 'package:dampchat/media/link_previews.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('previewLinksIn', () {
    test('finds website links and skips ones with their own cards', () {
      final links = previewLinksIn(
        'see https://example.com/post?id=1, '
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ '
        'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC '
        'https://media.giphy.com/media/abc/giphy.gif '
        'https://matrix.to/#/@a:b.c and www.flutter.dev.',
      );
      expect(links, [
        Uri.parse('https://example.com/post?id=1'),
        Uri.parse('https://www.flutter.dev'),
      ]);
    });

    test('lists a link once and at most max', () {
      expect(
        previewLinksIn('https://a.com https://a.com https://b.com', max: 1),
        [Uri.parse('https://a.com')],
      );
      expect(previewLinksIn('https://a.com https://a.com').length, 1);
    });
  });

  group('LinkPreview.fromResponse', () {
    final url = Uri.parse('https://example.com/a');

    test('reads Open Graph fields', () {
      final p = LinkPreview.fromResponse(url, {
        'og:title': '  A   title ',
        'og:description': 'Some text',
        'og:site_name': 'Example',
        'og:image': 'mxc://server/media',
        'og:image:width': 1200,
        'og:image:height': '630',
        'matrix:image:size': 1234,
      })!;
      expect(p.title, 'A title');
      expect(p.description, 'Some text');
      expect(p.siteLabel, 'Example');
      expect(p.image, Uri.parse('mxc://server/media'));
      expect(p.largeImage, isTrue);
    });

    test('nothing without a title or description', () {
      expect(LinkPreview.fromResponse(url, {'og:image': 'mxc://s/m'}), null);
    });

    test(
      'small or square images are thumbnails; host is the fallback label',
      () {
        final p = LinkPreview.fromResponse(
          Uri.parse('https://www.example.org/'),
          {
            'og:title': 'T',
            'og:image': 'mxc://s/m',
            'og:image:width': 200,
            'og:image:height': 200,
          },
        )!;
        expect(p.largeImage, isFalse);
        expect(p.siteLabel, 'example.org');
      },
    );

    test('ignores non-mxc images', () {
      final p = LinkPreview.fromResponse(url, {
        'og:title': 'T',
        'og:image': 'https://example.com/i.png',
      })!;
      expect(p.image, isNull);
    });
  });
}
