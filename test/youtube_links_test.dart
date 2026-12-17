import 'package:dampchat/media/youtube_card.dart';
import 'package:dampchat/media/youtube_links.dart';
import 'package:dampchat/media/youtube_player_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('watch, youtu.be, shorts, live and embed links', () {
    final w = youtubeLinkFor('https://www.youtube.com/watch?v=dQw4w9WgXcQ')!;
    expect(w.id, 'dQw4w9WgXcQ');
    expect(w.isShort, isFalse);
    expect(w.start, Duration.zero);

    expect(
      youtubeLinkFor('https://youtu.be/dQw4w9WgXcQ?si=x')!.id,
      'dQw4w9WgXcQ',
    );
    expect(
      youtubeLinkFor('https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=5')!.id,
      'dQw4w9WgXcQ',
    );
    final s = youtubeLinkFor('https://youtube.com/shorts/abcdefghijk')!;
    expect(s.isShort, isTrue);
    expect(s.watchUri.toString(), 'https://www.youtube.com/shorts/abcdefghijk');
    expect(
      youtubeLinkFor('https://www.youtube.com/live/abcdefghijk')!.id,
      'abcdefghijk',
    );
    expect(
      youtubeLinkFor('https://www.youtube.com/embed/abcdefghijk')!.id,
      'abcdefghijk',
    );
  });

  test('not videos', () {
    expect(youtubeLinkFor('https://www.youtube.com/@somechannel'), isNull);
    expect(
      youtubeLinkFor('https://www.youtube.com/playlist?list=PL123'),
      isNull,
    );
    expect(youtubeLinkFor('https://www.youtube.com/watch?v=short'), isNull);
    expect(
      youtubeLinkFor('https://music.youtube.com/watch?v=dQw4w9WgXcQ'),
      isNull,
    );
    expect(
      youtubeLinkFor('https://notyoutube.com/watch?v=dQw4w9WgXcQ'),
      isNull,
    );
    expect(youtubeLinkFor('ftp://youtu.be/dQw4w9WgXcQ'), isNull);
  });

  test('start times', () {
    expect(parseYoutubeTime('90'), const Duration(seconds: 90));
    expect(parseYoutubeTime('90s'), const Duration(seconds: 90));
    expect(parseYoutubeTime('1m30s'), const Duration(seconds: 90));
    expect(parseYoutubeTime('1h2m3s'), const Duration(seconds: 3723));
    expect(parseYoutubeTime('nonsense'), Duration.zero);
    expect(
      youtubeLinkFor('https://youtu.be/dQw4w9WgXcQ?t=42')!.start,
      const Duration(seconds: 42),
    );
    expect(
      youtubeLinkFor('https://www.youtube.com/watch?v=dQw4w9WgXcQ#t=1m')!.start,
      const Duration(minutes: 1),
    );
    expect(formatYoutubeTime(const Duration(seconds: 75)), '1:15');
    expect(formatYoutubeTime(const Duration(seconds: 3725)), '1:02:05');
  });

  test('finds links in text, once per video', () {
    final links = youtubeLinksIn(
      'look https://youtu.be/dQw4w9WgXcQ and www.youtube.com/watch?v=dQw4w9WgXcQ '
      'and https://www.youtube.com/shorts/abcdefghijk',
    );
    expect(links.map((l) => l.id), ['dQw4w9WgXcQ', 'abcdefghijk']);
  });

  test('embed uses youtube-nocookie and our origin', () {
    final link = youtubeLinkFor('https://youtu.be/dQw4w9WgXcQ')!;
    final uri = link.embedUri(
      start: const Duration(seconds: 12),
      origin: playerOrigin,
    );
    expect(uri.host, 'www.youtube-nocookie.com');
    expect(uri.path, '/embed/dQw4w9WgXcQ');
    expect(uri.queryParameters['start'], '12');
    expect(uri.queryParameters['origin'], playerOrigin);
    expect(uri.queryParameters['enablejsapi'], '1');
    expect(uri.queryParameters['fs'], '0');
    final html = youtubePlayerHtml(src: uri);
    expect(html, contains('"$uri"'));
    expect(youtubePlayerHtml(), contains('var src = null ||'));
    expect(uri.queryParameters.containsKey('mute'), isFalse);
    expect(link.embedUri(muted: true).queryParameters['mute'], '1');
  });
}
