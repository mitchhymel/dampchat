import 'dart:convert';

import 'package:dampchat/media/link_previews.dart';
import 'package:dampchat/media/tweet_card.dart';
import 'package:dampchat/media/tweet_links.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _fx = '''
{"code":200,"message":"OK","tweet":{"url":"https://x.com/elonmusk/status/1585341984679469056","id":"1585341984679469056","text":"Entering Twitter HQ – let that sink in!","author":{"screen_name":"elonmusk","name":"Elon Musk","avatar_url":"https://pbs.twimg.com/profile_images/1/a_200x200.jpg","verification":{"verified":true}},"replies":57962,"retweets":154279,"likes":1220473,"created_timestamp":1666809958,"possibly_sensitive":false,"views":null,"replying_to":null,
"media":{"all":[{"id":"1","url":"https://video.twimg.com/x/1920x1080/a.mp4?tag=14","thumbnail_url":"https://pbs.twimg.com/thumb.jpg","width":1920,"height":1080,"type":"video","variants":[{"url":"https://video.twimg.com/x/a.m3u8","bitrate":0,"content_type":"application/x-mpegURL"},{"url":"https://video.twimg.com/x/480.mp4","bitrate":256000,"content_type":"video/mp4"},{"url":"https://video.twimg.com/x/1280.mp4","bitrate":2176000,"content_type":"video/mp4"},{"url":"https://video.twimg.com/x/1920.mp4","bitrate":10368000,"content_type":"video/mp4"}]},
{"type":"photo","url":"https://pbs.twimg.com/media/p.jpg?name=orig","width":800,"height":532}]},
"poll":{"choices":[{"label":"Yes","count":30,"percentage":75},{"label":"No","count":10,"percentage":25}],"total_votes":40,"ends_at":"2022-10-27T18:45:58Z"},
"quote":{"id":"20","url":"https://x.com/jack/status/20","text":"just setting up my twttr","author":{"screen_name":"jack","name":"jack"},"created_timestamp":1142974214}}}
''';

const _vx = '''
{"tweetID":"20","tweetURL":"https://twitter.com/jack/status/20","user_name":"jack","user_screen_name":"jack","user_profile_image_url":"https://pbs.twimg.com/profile_images/1/a_normal.jpg","text":"hello https://t.co/abc","date_epoch":1142974214,"likes":5,"retweets":2,"replies":1,"media_extended":[{"type":"image","url":"https://pbs.twimg.com/media/q.jpg","size":{"width":10,"height":20}}],"qrt":null}
''';

void main() {
  test('post links on x.com, twitter.com and fixer domains', () {
    final a = tweetLinkFor(
      'https://x.com/elonmusk/status/1585341984679469056',
    )!;
    expect(a.id, '1585341984679469056');
    expect(a.handle, 'elonmusk');
    expect(
      a.canonicalUri.toString(),
      'https://x.com/elonmusk/status/1585341984679469056',
    );
    expect(tweetLinkFor('https://twitter.com/jack/status/20?s=20')!.id, '20');
    expect(tweetLinkFor('https://mobile.twitter.com/jack/status/20')!.id, '20');
    expect(tweetLinkFor('https://www.x.com/jack/status/20/photo/1')!.id, '20');
    expect(tweetLinkFor('https://fxtwitter.com/jack/status/20')!.id, '20');
    expect(tweetLinkFor('https://vxtwitter.com/jack/status/20')!.id, '20');
    expect(tweetLinkFor('https://fixupx.com/jack/status/20')!.id, '20');
    final i = tweetLinkFor('https://twitter.com/i/web/status/20')!;
    expect(i.id, '20');
    expect(i.handle, isNull);
    expect(i.canonicalUri.toString(), 'https://x.com/i/status/20');
  });

  test('not posts', () {
    expect(tweetLinkFor('https://x.com/jack'), isNull);
    expect(tweetLinkFor('https://x.com/home'), isNull);
    expect(tweetLinkFor('https://x.com/jack/status/abc'), isNull);
    expect(tweetLinkFor('https://example.com/jack/status/20'), isNull);
    expect(tweetLinkFor('https://notx.com/jack/status/20'), isNull);
  });

  test('links in text, each post once', () {
    final links = tweetLinksIn(
      'look https://x.com/jack/status/20 and https://twitter.com/jack/status/20 '
      'and https://x.com/a/status/1, https://x.com/b/status/2',
    );
    expect(links.map((l) => l.id), ['20', '1']);
  });

  test('website previews skip post links unless post cards are off', () {
    const text = 'https://x.com/jack/status/20 https://example.com/page';
    expect(previewLinksIn(text).map((u) => u.host), ['example.com']);
    expect(previewLinksIn(text, tweetCards: false).map((u) => u.host), [
      'x.com',
      'example.com',
    ]);
  });

  test('parses FxTwitter', () {
    final json = jsonDecode(_fx) as Map<String, Object?>;
    final t = Tweet.fromFxTwitter(
      (json['tweet'] as Map).cast<String, Object?>(),
    )!;
    expect(t.authorName, 'Elon Musk');
    expect(t.authorHandle, 'elonmusk');
    expect(t.verified, isTrue);
    expect(t.likes, 1220473);
    expect(t.views, isNull);
    expect(t.createdAt, DateTime.utc(2022, 10, 26, 18, 45, 58));
    expect(t.media, hasLength(2));
    expect(t.media[0].type, TweetMediaType.video);
    expect(t.media[0].imageUrl, 'https://pbs.twimg.com/thumb.jpg');
    expect(t.media[0].videoUrl, 'https://video.twimg.com/x/1280.mp4');
    expect(t.media[0].aspectRatio, closeTo(16 / 9, 0.01));
    expect(t.media[1].type, TweetMediaType.photo);
    expect(t.poll!.choices.map((c) => c.label), ['Yes', 'No']);
    expect(t.poll!.totalVotes, 40);
    expect(t.quote!.authorHandle, 'jack');
    expect(t.quote!.text, 'just setting up my twttr');
  });

  test('parses vxTwitter', () {
    final t = Tweet.fromVxTwitter(
      (jsonDecode(_vx) as Map).cast<String, Object?>(),
    )!;
    expect(t.authorHandle, 'jack');
    expect(t.text, 'hello');
    expect(t.avatarUrl, 'https://pbs.twimg.com/profile_images/1/a_200x200.jpg');
    expect(t.media.single.type, TweetMediaType.photo);
    expect(t.media.single.aspectRatio, 0.5);
    expect(t.quote, isNull);
  });

  test('loads from FxTwitter, falls back to vxTwitter', () async {
    final asked = <String>[];
    TweetCache.httpClient = () => MockClient((req) async {
      asked.add(req.url.host);
      if (req.url.host == 'api.fxtwitter.com') {
        return http.Response('oops', 500);
      }
      return http.Response(_vx, 200);
    });
    final t = await TweetCache.load(
      const TweetLink(url: 'https://x.com/jack/status/20', id: '20'),
    );
    expect(t!.authorHandle, 'jack');
    expect(asked, ['api.fxtwitter.com', 'api.vxtwitter.com']);

    TweetCache.httpClient = () =>
        MockClient((req) async => http.Response('{}', 404));
    expect(
      await TweetCache.load(
        const TweetLink(url: 'https://x.com/jack/status/9', id: '9'),
      ),
      isNull,
    );
  });

  test('compact counts', () {
    expect(compactCount(999), '999');
    expect(compactCount(1234), '1.2K');
    expect(compactCount(57962), '58K');
    expect(compactCount(1220473), '1.2M');
    expect(compactCount(2000), '2K');
  });
}
