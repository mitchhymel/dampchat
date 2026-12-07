import 'package:dampchat/media/tweet_embed_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('embed URL', () {
    expect(
      tweetEmbedUri('20', dark: true).toString(),
      'https://platform.twitter.com/embed/Tweet.html?id=20&theme=dark&dnt=true',
    );
    expect(
      tweetEmbedUri('20', dark: false).toString(),
      startsWith(tweetEmbedPrefix),
    );
  });

  test('reads twttr.private.resize messages', () {
    const msg =
        '{"twttr.embed":{"id":"0","method":"twttr.private.resize","params":[{"height":512.5,"width":440}]}}';
    expect(tweetEmbedHeightFromMessage(msg), 512.5);
    expect(
      tweetEmbedHeightFromMessage({
        'twttr.embed': {
          'method': 'twttr.private.resize',
          'params': [
            {'height': 300},
          ],
        },
      }),
      300,
    );
    expect(tweetEmbedHeightFromMessage('{"other":1}'), isNull);
    expect(tweetEmbedHeightFromMessage('not json'), isNull);
  });

  test('measure script uses the given channel', () {
    expect(
      tweetEmbedMeasureScript('DampTweet'),
      contains('window["DampTweet"]'),
    );
    expect(
      tweetEmbedMeasureScript(null),
      contains('chrome.webview.postMessage'),
    );
  });
}
