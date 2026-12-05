import 'package:dampchat/media/music_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Spotify tracks, albums and playlists', () {
    final t = musicLinkFor(
      'https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=abc',
    )!;
    expect(t.service, MusicService.spotify);
    expect(t.kind, MusicKind.song);
    expect(t.id, '4cOdK2wGLETKBW3PvgPWqT');
    expect(
      t.embedUri.toString(),
      'https://open.spotify.com/embed/track/4cOdK2wGLETKBW3PvgPWqT',
    );
    final a = musicLinkFor(
      'https://open.spotify.com/intl-de/album/6XhjNHCyCDyyGJRM5mg40G',
    )!;
    expect(a.kind, MusicKind.album);
    expect(a.id, '6XhjNHCyCDyyGJRM5mg40G');
    expect(
      musicLinkFor(
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
      )!.kind,
      MusicKind.playlist,
    );
    expect(
      musicLinkFor('https://open.spotify.com/artist/0gxyHStUsqpMadRV0Di1Qt'),
      isNull,
    );
    expect(musicLinkFor('https://open.spotify.com/track/short'), isNull);
  });

  test('Apple Music songs and albums', () {
    final s = musicLinkFor(
      'https://music.apple.com/us/album/never-gonna-give-you-up/1559523357?i=1559523359',
    )!;
    expect(s.service, MusicService.appleMusic);
    expect(s.kind, MusicKind.song);
    expect(s.id, '1559523359');
    expect(s.country, 'us');
    final a = musicLinkFor(
      'https://music.apple.com/gb/album/whenever-you-need-somebody/1559523357',
    )!;
    expect(a.kind, MusicKind.album);
    expect(a.id, '1559523357');
    expect(
      a.embedUri.host,
      'embed.music.apple.com',
    );
    expect(
      musicLinkFor('https://music.apple.com/us/song/never-gonna/1559523359')!
          .kind,
      MusicKind.song,
    );
    expect(musicLinkFor('https://music.apple.com/us/artist/x/123'), isNull);
  });

  test('YouTube Music', () {
    final v = musicLinkFor('https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=x')!;
    expect(v.service, MusicService.youtubeMusic);
    expect(v.id, 'dQw4w9WgXcQ');
    expect(
      musicLinkFor('https://music.youtube.com/playlist?list=PL123')!.kind,
      MusicKind.playlist,
    );
    expect(musicLinkFor('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), isNull);
  });

  test('finds links in text', () {
    final links = musicLinksIn(
      'listen https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT and '
      'https://example.com and '
      'https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT',
    );
    expect(links, hasLength(1));
  });
}
