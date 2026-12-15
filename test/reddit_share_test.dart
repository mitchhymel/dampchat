import 'package:dampchat/media/link_previews.dart';
import 'package:dampchat/media/reddit_share.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const share = 'https://www.reddit.com/r/nbacirclejerk/s/dB4xgarWw5';
  const post =
      'https://www.reddit.com/r/nbacirclejerk/comments/1hecq2x/some_title/'
      '?share_id=abc&utm_medium=android_app';

  test('spots share links', () {
    expect(isRedditShareLink(share), isTrue);
    expect(isRedditShareLink('https://reddit.com/r/aww/s/AbCd1234'), isTrue);
    expect(
      isRedditShareLink('https://www.reddit.com/u/someone/s/AbCd1234'),
      isTrue,
    );
    expect(
      isRedditShareLink('https://www.reddit.com/r/aww/comments/90bu6w/'),
      isFalse,
    );
    expect(isRedditShareLink('https://www.reddit.com/r/aww/'), isFalse);
    expect(isRedditShareLink('https://example.com/r/aww/s/AbCd1234'), isFalse);
    expect(
      redditShareLinksIn(
        'look $share and www.reddit.com/r/aww/s/Zz99 and $share',
      ),
      [share, 'https://www.reddit.com/r/aww/s/Zz99'],
    );
  });

  test('website previews skip share links unless Reddit cards are off', () {
    const text = '$share https://example.com/page';
    expect(previewLinksIn(text).map((u) => u.host), ['example.com']);
    expect(previewLinksIn(text, redditPosts: false).map((u) => u.host), [
      'www.reddit.com',
      'example.com',
    ]);
  });

  group('resolve', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      RedditShareResolver.reset();
      RedditShareResolver.askReddit = true;
    });

    test('follows the redirect without loading the post page', () async {
      final asked = <Uri>[];
      RedditShareResolver.httpClient = MockClient((req) async {
        asked.add(req.url);
        expect(req.followRedirects, isFalse);
        return http.Response('', 301, headers: {'location': post});
      });
      final p = (await RedditShareResolver.resolve(null, share))!;
      expect(p.id, '1hecq2x');
      expect(
        p.embedUri(dark: true).toString(),
        startsWith(
          'https://embed.reddit.com/r/nbacirclejerk/comments/1hecq2x/some_title/?embed=true',
        ),
      );
      expect(asked, [Uri.parse(share)]);
      // Saved: known straight away, and not asked again.
      expect(RedditShareResolver.known(share)!.id, '1hecq2x');
      await RedditShareResolver.resolve(null, share);
      expect(asked, hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('reddit.shareLinks'), contains('1hecq2x'));
    });

    test('follows a relative redirect hop first', () async {
      RedditShareResolver.httpClient = MockClient((req) async {
        if (req.url.host == 'reddit.com') {
          return http.Response(
            '',
            302,
            headers: {
              'location': 'https://www.reddit.com/r/nbacirclejerk/s/dB4xgarWw5',
            },
          );
        }
        return http.Response(
          '',
          301,
          headers: {
            'location': '/r/nbacirclejerk/comments/1hecq2x/some_title/',
          },
        );
      });
      final p = await RedditShareResolver.resolve(
        null,
        'https://reddit.com/r/nbacirclejerk/s/dB4xgarWw5',
      );
      expect(p!.id, '1hecq2x');
    });

    test('reads the post link from a page answer', () async {
      RedditShareResolver.httpClient = MockClient(
        (_) async => http.Response(
          '<html><head><shreddit-redirect href="/r/nbacirclejerk/comments/1hecq2x/t/?a=1&amp;b=2">'
          '</shreddit-redirect></head></html>',
          200,
        ),
      );
      expect((await RedditShareResolver.resolve(null, share))!.id, '1hecq2x');
    });

    test('null when Reddit and the homeserver both fail', () async {
      RedditShareResolver.httpClient = MockClient(
        (_) async => http.Response('blocked', 403),
      );
      expect(await RedditShareResolver.resolve(null, share), isNull);
      expect(RedditShareResolver.known(share), isNull);
    });
  });

  test('finds post links in page markup', () {
    expect(
      RedditShareResolver.postLinkInPage(
        '<meta property="og:url" content="https://www.reddit.com/r/a/comments/abc123/x/">',
      ),
      'https://www.reddit.com/r/a/comments/abc123/x/',
    );
    expect(
      RedditShareResolver.postLinkInPage(
        '<link rel="canonical" href="https://www.reddit.com/r/a/">',
      ),
      isNull,
    );
  });
}
