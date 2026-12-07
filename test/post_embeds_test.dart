import 'package:dampchat/media/link_previews.dart';
import 'package:dampchat/media/post_embeds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('X', () {
    test('post links on x.com, twitter.com and fixer domains', () {
      final a = xPostFor('https://x.com/elonmusk/status/1585341984679469056')!;
      expect(a.site, PostSite.x);
      expect(a.id, '1585341984679469056');
      expect(
        a.embedUri(dark: true).toString(),
        'https://platform.twitter.com/embed/Tweet.html'
        '?id=1585341984679469056&theme=dark&dnt=true',
      );
      expect(a.embedUri(dark: false).toString(), contains('theme=light'));
      expect(a.embedUri(dark: true).toString(), startsWith(a.embedPrefix));
      for (final url in [
        'https://twitter.com/jack/status/20?s=20',
        'https://mobile.twitter.com/jack/status/20',
        'https://www.x.com/jack/status/20/photo/1',
        'https://fxtwitter.com/jack/status/20',
        'https://vxtwitter.com/jack/status/20',
        'https://fixupx.com/jack/status/20',
        'https://twitter.com/i/web/status/20',
      ]) {
        expect(xPostFor(url)?.id, '20', reason: url);
      }
    });

    test('not posts', () {
      expect(xPostFor('https://x.com/jack'), isNull);
      expect(xPostFor('https://x.com/home'), isNull);
      expect(xPostFor('https://x.com/jack/status/abc'), isNull);
      expect(xPostFor('https://example.com/jack/status/20'), isNull);
      expect(xPostFor('https://notx.com/jack/status/20'), isNull);
    });
  });

  group('Reddit', () {
    test('post, comment and short links', () {
      final p = redditPostFor(
        'https://www.reddit.com/r/aww/comments/90bu6w/heat_index_was_110/?utm_source=share',
      )!;
      expect(p.site, PostSite.reddit);
      expect(p.id, '90bu6w');
      expect(
        p.embedUri(dark: true).toString(),
        'https://embed.reddit.com/r/aww/comments/90bu6w/heat_index_was_110/'
        '?embed=true&showmedia=true&showmore=false&depth=1&theme=dark',
      );
      expect(p.embedUri(dark: true).toString(), startsWith(p.embedPrefix));

      final c = redditPostFor(
        'https://old.reddit.com/r/aww/comments/90bu6w/heat_index_was_110/e2sz7kd/',
      )!;
      expect(c.id, '90bu6w/e2sz7kd');
      expect(
        c.embedUri(dark: false).toString(),
        startsWith(
          'https://embed.reddit.com/r/aww/comments/90bu6w/heat_index_was_110/e2sz7kd/?',
        ),
      );

      final bare = redditPostFor('https://reddit.com/r/aww/comments/90bu6w')!;
      expect(bare.embedUri(dark: true).path, '/r/aww/comments/90bu6w/');

      final short = redditPostFor('https://redd.it/90bu6w')!;
      expect(short.id, '90bu6w');
      expect(short.embedUri(dark: true).path, '/comments/90bu6w/');
    });

    test('not posts', () {
      expect(redditPostFor('https://www.reddit.com/r/aww/'), isNull);
      expect(redditPostFor('https://www.reddit.com/r/aww/s/AbCdEf'), isNull);
      expect(redditPostFor('https://www.reddit.com/user/someone'), isNull);
      expect(redditPostFor('https://example.com/r/a/comments/90bu6w/'), isNull);
    });
  });

  test('finds posts in text, each once, only for sites turned on', () {
    const text =
        'look https://x.com/jack/status/20 and https://twitter.com/jack/status/20 '
        'and https://www.reddit.com/r/aww/comments/90bu6w/x/ and https://x.com/a/status/1';
    expect(postEmbedsIn(text).map((p) => p.id), ['20', '90bu6w']);
    expect(postEmbedsIn(text, max: 3).map((p) => p.id), ['20', '90bu6w', '1']);
    expect(postEmbedsIn(text, x: false).map((p) => p.id), ['90bu6w']);
    expect(postEmbedsIn(text, x: false, reddit: false), isEmpty);
  });

  test('website previews skip post links unless their cards are off', () {
    const text =
        'https://x.com/jack/status/20 https://www.reddit.com/r/aww/comments/90bu6w/ '
        'https://example.com/page';
    expect(previewLinksIn(text, max: 3).map((u) => u.host), ['example.com']);
    expect(previewLinksIn(text, max: 3, xPosts: false).map((u) => u.host), [
      'x.com',
      'example.com',
    ]);
    expect(
      previewLinksIn(text, max: 3, redditPosts: false).map((u) => u.host),
      ['www.reddit.com', 'example.com'],
    );
  });

  test('reads resize messages from X and Reddit embeds', () {
    expect(
      embedHeightFromMessage(
        '{"twttr.embed":{"method":"twttr.private.resize","params":[{"height":512.5,"width":440}]}}',
      ),
      512.5,
    );
    expect(embedHeightFromMessage({'type': 'resize.embed', 'data': 300}), 300);
    expect(embedHeightFromMessage('{"type":"resize.embed","data":420}'), 420);
    expect(embedHeightFromMessage('{"other":1}'), isNull);
    expect(embedHeightFromMessage('not json'), isNull);
    expect(embedHeightFromMessage({'type': 'resize.embed', 'data': 0}), isNull);
  });

  test('measure script uses the given channel', () {
    expect(embedMeasureScript('DampEmbed'), contains('window["DampEmbed"]'));
    expect(embedMeasureScript(null), contains('chrome.webview.postMessage'));
  });
}
