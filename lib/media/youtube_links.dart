import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../formatting/links.dart';

/// A link to one YouTube video (a normal video, a Short or a live stream).
/// YouTube Music links are music cards instead, see music_links.dart.
@immutable
class YoutubeLink {
  final String url;

  /// The 11 character video id.
  final String id;

  /// Where the link says to start (`t=90`, `t=1m30s`, `start=90`).
  final Duration start;

  /// A Short: a vertical video.
  final bool isShort;

  const YoutubeLink({
    required this.url,
    required this.id,
    this.start = Duration.zero,
    this.isShort = false,
  });

  /// The page the link opens on youtube.com, for oEmbed.
  Uri get watchUri => isShort
      ? Uri.https('www.youtube.com', '/shorts/$id')
      : Uri.https('www.youtube.com', '/watch', {'v': id});

  /// YouTube's own still for the video. hqdefault exists for every video
  /// (480x360, letterboxed, so show it with BoxFit.cover).
  Uri get thumbnailUri => Uri.https('i.ytimg.com', '/vi/$id/hqdefault.jpg');

  /// The embeddable player, on youtube-nocookie.com so YouTube doesn't set
  /// cookies until the video plays.
  Uri embedUri({
    Duration start = Duration.zero,
    bool autoplay = true,
    bool muted = false,
    bool fullscreenButton = false,
    String? origin,
  }) => Uri.https('www.youtube-nocookie.com', '/embed/$id', {
    'autoplay': autoplay ? '1' : '0',
    if (muted) 'mute': '1',
    'playsinline': '1',
    'rel': '0',
    'fs': fullscreenButton ? '1' : '0',
    if (start.inSeconds > 0) 'start': '${start.inSeconds}',
    if (origin != null) ...{
      'enablejsapi': '1',
      'origin': origin,
      'widget_referrer': origin,
    },
  });

  @override
  bool operator ==(Object other) => other is YoutubeLink && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Links in [text] to YouTube videos, at most [max], in the order they
/// appear. The same video linked twice shows once.
List<YoutubeLink> youtubeLinksIn(String text, {int max = 2}) {
  final out = <YoutubeLink>[];
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    final link = youtubeLinkFor(url);
    if (link != null && !out.any((l) => l.id == link.id)) out.add(link);
    if (out.length >= max) break;
  }
  return out;
}

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
const _hosts = {
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'youtube-nocookie.com',
  'www.youtube-nocookie.com',
};

/// The video [url] points to, or null if it isn't a YouTube video link.
YoutubeLink? youtubeLinkFor(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  String? id;
  var short = false;

  if (host == 'youtu.be') {
    id = seg.firstOrNull;
  } else if (_hosts.contains(host)) {
    switch (seg.firstOrNull) {
      case 'watch':
        id = uri.queryParameters['v'];
      case 'shorts':
        id = seg.elementAtOrNull(1);
        short = true;
      case 'live' || 'embed' || 'v' || 'e':
        id = seg.elementAtOrNull(1);
    }
  }
  if (id == null || !_videoId.hasMatch(id)) return null;
  final q = uri.queryParameters;
  return YoutubeLink(
    url: url,
    id: id,
    isShort: short,
    start: parseYoutubeTime(q['t'] ?? q['start'] ?? _fragmentTime(uri)),
  );
}

String? _fragmentTime(Uri uri) {
  final f = uri.fragment;
  return f.startsWith('t=') ? f.substring(2) : null;
}

final _timeParts = RegExp(r'^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s?)?$');

/// `90`, `90s`, `1m30s`, `1h2m3s` -> a duration. Anything else is zero.
@visibleForTesting
Duration parseYoutubeTime(String? t) {
  if (t == null || t.isEmpty) return Duration.zero;
  final m = _timeParts.firstMatch(t.toLowerCase());
  if (m == null) return Duration.zero;
  int n(int g) => int.tryParse(m.group(g) ?? '') ?? 0;
  return Duration(hours: n(1), minutes: n(2), seconds: n(3));
}

/// What a card shows for a YouTube video, from YouTube's oEmbed (no key
/// needed).
@immutable
class YoutubeInfo {
  final String title;
  final String? channel;
  final Uri? thumbnail;

  const YoutubeInfo({required this.title, this.channel, this.thumbnail});
}

/// Fetches YouTube oEmbed details, keeping recent ones in memory so
/// scrolling back doesn't ask YouTube again.
class YoutubeInfoCache {
  YoutubeInfoCache._();

  static const _maxEntries = 200;
  static final _entries = <String, Future<YoutubeInfo>>{};
  static final _client = http.Client();

  static Future<YoutubeInfo> load(YoutubeLink link) {
    final hit = _entries.remove(link.id);
    if (hit != null) {
      _entries[link.id] = hit;
      return hit;
    }
    final future = _fetch(link);
    _entries[link.id] = future;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    future.then(
      (_) {},
      onError: (Object _) {
        if (identical(_entries[link.id], future)) _entries.remove(link.id);
      },
    );
    return future;
  }

  static Future<YoutubeInfo> _fetch(YoutubeLink link) async {
    // Browsers block reading youtube.com/oembed from another site.
    if (kIsWeb) throw UnsupportedError('oEmbed needs a native app');
    final res = await _client
        .get(
          Uri.https('www.youtube.com', '/oembed', {
            'url': link.watchUri.toString(),
            'format': 'json',
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', res.request?.url);
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    final thumb = Uri.tryParse(data['thumbnail_url'] as String? ?? '');
    return YoutubeInfo(
      title: data['title'] as String? ?? 'YouTube video',
      channel: data['author_name'] as String?,
      thumbnail: thumb != null && thumb.scheme == 'https' ? thumb : null,
    );
  }
}
