import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../formatting/links.dart';

/// Which music service a link belongs to.
enum MusicService {
  spotify('Spotify'),
  appleMusic('Apple Music'),
  youtubeMusic('YouTube Music');

  final String label;
  const MusicService(this.label);
}

/// What a music link points to. Podcast episodes, podcasts (shows) and
/// artists are Spotify only.
enum MusicKind { song, album, playlist, episode, show, artist }

/// A link to a song, album or playlist on a music service.
@immutable
class MusicLink {
  final String url;
  final MusicService service;
  final MusicKind kind;

  /// The service's id for the item: a Spotify id, an iTunes id, a YouTube
  /// video or playlist id.
  final String id;

  /// Apple Music only: the storefront (`us`, `gb`, ...) from the link.
  final String? country;

  const MusicLink({
    required this.url,
    required this.service,
    required this.kind,
    required this.id,
    this.country,
  });

  /// The service's own embeddable player for this item. Spotify and Apple
  /// Music links show it wherever there's a webview; YouTube Music links
  /// show it on web (the apps use the YouTube card for songs).
  Uri get embedUri => switch (service) {
    MusicService.spotify => Uri.https(
      'open.spotify.com',
      '/embed/${_spotifyType(kind)}/$id',
    ),
    MusicService.appleMusic => _appleEmbed(),
    MusicService.youtubeMusic =>
      kind == MusicKind.playlist
          ? Uri.https('www.youtube-nocookie.com', '/embed/videoseries', {
              'list': id,
            })
          : Uri.https('www.youtube-nocookie.com', '/embed/$id'),
  };

  /// Height the embed above wants, in logical pixels.
  double get embedHeight => switch (service) {
    // The sizes Spotify's own embed code uses: compact for a song,
    // episode and podcast players, a track list for the rest.
    MusicService.spotify => switch (kind) {
      MusicKind.song => 152,
      MusicKind.episode || MusicKind.show => 232,
      _ => 352,
    },
    MusicService.appleMusic => kind == MusicKind.song ? 175 : 450,
    MusicService.youtubeMusic => 202,
  };

  /// Pages starting with this stay in the player's webview.
  String get embedPrefix => switch (service) {
    MusicService.spotify => spotifyEmbedPrefix,
    MusicService.appleMusic => appleMusicEmbedPrefix,
    MusicService.youtubeMusic => 'https://www.youtube-nocookie.com/embed/',
  };

  Uri _appleEmbed() {
    final u = Uri.parse(url);
    return u.replace(host: 'embed.music.apple.com');
  }

  @override
  bool operator ==(Object other) => other is MusicLink && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

String _spotifyType(MusicKind kind) => switch (kind) {
  MusicKind.song => 'track',
  MusicKind.album => 'album',
  MusicKind.playlist => 'playlist',
  MusicKind.episode => 'episode',
  MusicKind.show => 'show',
  MusicKind.artist => 'artist',
};

/// Spotify's embed pages; anything else a Spotify player links to opens in
/// the browser (or the Spotify app).
const spotifyEmbedPrefix = 'https://open.spotify.com/embed';

/// Apple Music's embed pages, likewise.
const appleMusicEmbedPrefix = 'https://embed.music.apple.com/';

/// Links in [text] to songs, albums or playlists on Spotify, Apple Music or
/// YouTube Music, and podcasts, episodes and artists on Spotify. At most [max], in the order they appear.
List<MusicLink> musicLinksIn(String text, {int max = 3}) {
  final out = <MusicLink>[];
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    final link = musicLinkFor(url);
    if (link != null && !out.contains(link)) out.add(link);
    if (out.length >= max) break;
  }
  return out;
}

final _spotifyId = RegExp(r'^[A-Za-z0-9]{22}$');
final _digits = RegExp(r'^\d+$');
final _youtubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// The music item [url] points to, or null if it isn't one we preview.
MusicLink? musicLinkFor(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();

  // open.spotify.com/[intl-xx/]track|album|playlist|episode|show|artist/<id>
  if (host == 'open.spotify.com' || host == 'play.spotify.com') {
    final s = seg.isNotEmpty && seg.first.startsWith('intl-')
        ? seg.sublist(1)
        : seg;
    if (s.length < 2 || !_spotifyId.hasMatch(s[1])) return null;
    final kind = switch (s[0]) {
      'track' => MusicKind.song,
      'album' => MusicKind.album,
      'playlist' => MusicKind.playlist,
      'episode' => MusicKind.episode,
      'show' => MusicKind.show,
      'artist' => MusicKind.artist,
      _ => null,
    };
    if (kind == null) return null;
    return MusicLink(
      url: url,
      service: MusicService.spotify,
      kind: kind,
      id: s[1],
    );
  }

  // music.apple.com/<cc>/album/<slug>/<albumId>[?i=<songId>]
  // music.apple.com/<cc>/song/<slug>/<songId>
  if (host == 'music.apple.com' || host == 'geo.music.apple.com') {
    if (seg.length < 3) return null;
    final country = seg[0].length == 2 ? seg[0].toLowerCase() : null;
    final rest = country == null ? seg : seg.sublist(1);
    if (rest.isEmpty) return null;
    final last = rest.last;
    final songId = uri.queryParameters['i'];
    if (rest[0] == 'album' && songId != null && _digits.hasMatch(songId)) {
      return MusicLink(
        url: url,
        service: MusicService.appleMusic,
        kind: MusicKind.song,
        id: songId,
        country: country,
      );
    }
    if (!_digits.hasMatch(last)) return null;
    final kind = switch (rest[0]) {
      'song' => MusicKind.song,
      'album' => MusicKind.album,
      _ => null,
    };
    if (kind == null) return null;
    return MusicLink(
      url: url,
      service: MusicService.appleMusic,
      kind: kind,
      id: last,
      country: country,
    );
  }

  // music.youtube.com/watch?v=<id>, music.youtube.com/playlist?list=<id>
  if (host == 'music.youtube.com') {
    final v = uri.queryParameters['v'];
    if (seg.firstOrNull == 'watch' && v != null && _youtubeId.hasMatch(v)) {
      return MusicLink(
        url: url,
        service: MusicService.youtubeMusic,
        kind: MusicKind.song,
        id: v,
      );
    }
    final list = uri.queryParameters['list'];
    if (seg.firstOrNull == 'playlist' && list != null && list.isNotEmpty) {
      return MusicLink(
        url: url,
        service: MusicService.youtubeMusic,
        kind: MusicKind.playlist,
        id: list,
      );
    }
  }
  return null;
}

/// What a card shows for a music link.
@immutable
class MusicPreview {
  final MusicLink link;
  final String title;
  final String? artist;
  final String? album;

  /// Cover art, roughly 300 px square.
  final Uri? artwork;

  /// A short clip (usually 30 s) we can play, or null if the service gives
  /// none (YouTube) or the item has none.
  final Uri? previewAudio;

  /// For albums and playlists: the song [previewAudio] is from, and how
  /// many songs there are.
  final String? previewTrack;
  final int? trackCount;

  const MusicPreview({
    required this.link,
    required this.title,
    this.artist,
    this.album,
    this.artwork,
    this.previewAudio,
    this.previewTrack,
    this.trackCount,
  });
}

/// Fetches music link previews, keeping recent ones in memory so
/// scrolling back doesn't ask the service again.
class MusicPreviewCache {
  MusicPreviewCache._();

  static const _maxEntries = 200;
  static final _entries = <String, Future<MusicPreview>>{};
  static final _client = http.Client();

  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

  static Future<MusicPreview> load(MusicLink link) {
    final hit = _entries.remove(link.url);
    if (hit != null) {
      _entries[link.url] = hit;
      return hit;
    }
    final future = _fetch(link);
    _entries[link.url] = future;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    future.then(
      (_) {},
      onError: (Object _) {
        if (identical(_entries[link.url], future)) _entries.remove(link.url);
      },
    );
    return future;
  }

  static Future<MusicPreview> _fetch(MusicLink link) => switch (link.service) {
    MusicService.spotify => _spotify(link),
    MusicService.appleMusic => _apple(link),
    MusicService.youtubeMusic => _youtube(link),
  };

  /// Spotify only puts song details in a page's tags for link-preview
  /// crawlers, which is what this is.
  static const _previewAgent = 'facebookexternalhit/1.1';

  static Future<String> _get(Uri uri, {String userAgent = _userAgent}) async {
    final res = await _client
        .get(uri, headers: kIsWeb ? null : {'User-Agent': userAgent})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', uri);
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  // ---- Spotify ----------------------------------------------------------

  static final _nextData = RegExp(
    r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  );

  /// Reads the data behind Spotify's embeddable player
  /// (open.spotify.com/embed/...). Since Nov 2024 Spotify's Web API no
  /// longer gives new apps preview clips, but the embed still has them.
  /// Browsers block reading the page, so on web the card shows the
  /// embed itself instead.
  static Future<MusicPreview> _spotify(MusicLink link) async {
    if (kIsWeb) throw UnsupportedError('Spotify pages need a native app');
    final html = await _get(link.embedUri);
    final json = _nextData.firstMatch(html)?.group(1);
    if (json == null) throw const FormatException('No player data');
    final data = jsonDecode(json);
    final entity = _path(data, [
      'props',
      'pageProps',
      'state',
      'data',
      'entity',
    ]);
    if (entity is! Map) throw const FormatException('No entity');

    final title = (entity['name'] ?? entity['title']) as String?;
    if (title == null) throw const FormatException('No title');
    final artwork = _spotifyArt(entity);

    if (link.kind == MusicKind.song) {
      final artists = (entity['artists'] as List?)
          ?.map((a) => a is Map ? a['name'] : null)
          .whereType<String>()
          .join(', ');
      return MusicPreview(
        link: link,
        title: title,
        artist: (artists == null || artists.isEmpty)
            ? entity['subtitle'] as String?
            : artists,
        album: await _spotifyAlbumOf(link).catchError((_) => null),
        artwork: artwork,
        previewAudio: _uri(_path(entity, ['audioPreview', 'url'])),
      );
    }

    final tracks = (entity['trackList'] as List?) ?? const [];
    Map? first;
    for (final t in tracks) {
      if (t is Map && _path(t, ['audioPreview', 'url']) is String) {
        first = t;
        break;
      }
    }
    return MusicPreview(
      link: link,
      title: title,
      artist: entity['subtitle'] as String?,
      album: link.kind == MusicKind.album ? title : null,
      artwork: artwork,
      previewAudio: first == null
          ? null
          : _uri(_path(first, ['audioPreview', 'url'])),
      previewTrack: first?['title'] as String?,
      trackCount: tracks.length,
    );
  }

  static Uri? _spotifyArt(Map entity) {
    final images =
        (_path(entity, ['visualIdentity', 'image']) as List?) ??
        (_path(entity, ['coverArt', 'sources']) as List?) ??
        const [];
    Map? best;
    for (final i in images) {
      if (i is! Map || i['url'] is! String) continue;
      final w = (i['maxWidth'] ?? i['width'] ?? 0) as num;
      final bw = (best?['maxWidth'] ?? best?['width'] ?? 0) as num;
      // Closest to 300 px, preferring larger.
      if (best == null || (w - 300).abs() < (bw - 300).abs()) best = i;
    }
    return _uri(best?['url']);
  }

  static final _ogDescription = RegExp(
    r'''<meta[^>]+(?:property|name)=["']og:description["'][^>]*>''',
    caseSensitive: false,
  );
  static final _content = RegExp(
    r'''content=["']([^"']*)["']''',
    caseSensitive: false,
  );

  /// The track embed doesn't name the album, but the track page's
  /// description does: "Artist · Album · Song · 1987".
  static Future<String?> _spotifyAlbumOf(MusicLink link) async {
    final html = await _get(
      Uri.https('open.spotify.com', '/track/${link.id}'),
      userAgent: _previewAgent,
    );
    final tag = _ogDescription.firstMatch(html)?.group(0);
    final desc = tag == null ? null : _content.firstMatch(tag)?.group(1);
    if (desc == null) return null;
    final parts = _unescape(desc).split(' · ');
    if (parts.length >= 3 && parts[parts.length - 2] == 'Song') {
      return parts[parts.length - 3];
    }
    if (parts.length == 4) return parts[1];
    return null;
  }

  // ---- Apple Music --------------------------------------------------------

  /// Apple's iTunes lookup API: free, no key, and includes a preview clip.
  static Future<MusicPreview> _apple(MusicLink link) async {
    final query = {
      'id': link.id,
      'country': link.country ?? 'us',
      if (link.kind == MusicKind.album) 'entity': 'song',
    };
    final body = await _get(Uri.https('itunes.apple.com', '/lookup', query));
    final results = (jsonDecode(body)['results'] as List?) ?? const [];
    if (results.isEmpty) throw const FormatException('Not found');
    final main = results.first as Map;
    final songs = results
        .whereType<Map>()
        .where((r) => r['wrapperType'] == 'track')
        .toList();
    Uri? art(Map r) {
      final s = r['artworkUrl100'] as String?;
      return s == null ? null : _uri(s.replaceFirst('100x100bb', '300x300bb'));
    }

    if (link.kind == MusicKind.song) {
      return MusicPreview(
        link: link,
        title: (main['trackName'] ?? main['collectionName']) as String,
        artist: main['artistName'] as String?,
        album: main['collectionName'] as String?,
        artwork: art(main),
        previewAudio: _uri(main['previewUrl']),
      );
    }
    final first = songs.where((s) => s['previewUrl'] is String).firstOrNull;
    return MusicPreview(
      link: link,
      title: main['collectionName'] as String,
      artist: main['artistName'] as String?,
      album: main['collectionName'] as String?,
      artwork: art(main),
      previewAudio: first == null ? null : _uri(first['previewUrl']),
      previewTrack: first?['trackName'] as String?,
      trackCount: (main['trackCount'] as num?)?.toInt() ?? songs.length,
    );
  }

  // ---- YouTube Music ------------------------------------------------------

  /// YouTube's oEmbed gives a title, channel and thumbnail. YouTube has no
  /// audio clips outside its own player, so these cards don't play.
  static Future<MusicPreview> _youtube(MusicLink link) async {
    if (kIsWeb) throw UnsupportedError('Embedded on web');
    final page = link.kind == MusicKind.playlist
        ? Uri.https('www.youtube.com', '/playlist', {'list': link.id})
        : Uri.https('www.youtube.com', '/watch', {'v': link.id});
    final body = await _get(
      Uri.https('www.youtube.com', '/oembed', {
        'url': page.toString(),
        'format': 'json',
      }),
    );
    final data = jsonDecode(body) as Map;
    var artist = data['author_name'] as String?;
    // Auto-generated music channels are named "<Artist> - Topic".
    if (artist != null && artist.endsWith(' - Topic')) {
      artist = artist.substring(0, artist.length - 8);
    }
    return MusicPreview(
      link: link,
      title: data['title'] as String? ?? 'YouTube Music',
      artist: artist,
      artwork: _uri(data['thumbnail_url']),
    );
  }

  // ---- helpers ------------------------------------------------------------

  static Object? _path(Object? data, List<String> keys) {
    var cur = data;
    for (final k in keys) {
      if (cur is! Map) return null;
      cur = cur[k];
    }
    return cur;
  }

  static Uri? _uri(Object? s) {
    if (s is! String) return null;
    final u = Uri.tryParse(s);
    return u != null && u.scheme == 'https' ? u : null;
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}
