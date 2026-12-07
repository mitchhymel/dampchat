import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../formatting/links.dart';

/// A link to one post on X (Twitter): `x.com/<user>/status/<id>`, the same
/// on twitter.com, mobile.twitter.com, and the fxtwitter / vxtwitter /
/// fixupx embed-fixer domains people often paste instead.
@immutable
class TweetLink {
  final String url;

  /// The post's numeric id.
  final String id;

  /// The account in the link, when it names one (`/i/status/<id>` doesn't).
  final String? handle;

  const TweetLink({required this.url, required this.id, this.handle});

  /// The post on x.com, which is what tapping the card opens.
  Uri get canonicalUri => Uri.https('x.com', '/${handle ?? 'i'}/status/$id');

  @override
  bool operator ==(Object other) => other is TweetLink && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

const _tweetHosts = {
  'x.com',
  'twitter.com',
  'mobile.twitter.com',
  'mobile.x.com',
  'fxtwitter.com',
  'vxtwitter.com',
  'fixupx.com',
  'fixvx.com',
  'twittpr.com',
  'nitter.net',
};

/// The post [url] links to, or null if it isn't a link to an X post.
TweetLink? tweetLinkFor(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
    return null;
  }
  var host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  if (!_tweetHosts.contains(host)) return null;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  // /<user>/status/<id>, /<user>/statuses/<id>, /i/web/status/<id>,
  // /i/status/<id>, optionally followed by /photo/1, /video/1 and so on.
  for (var i = 0; i + 1 < segs.length; i++) {
    final s = segs[i].toLowerCase();
    if (s != 'status' && s != 'statuses') continue;
    final id = segs[i + 1];
    if (!RegExp(r'^\d{1,25}$').hasMatch(id)) return null;
    final user = i > 0 ? segs[i - 1] : null;
    final handle =
        user != null &&
            user.toLowerCase() != 'i' &&
            user.toLowerCase() != 'web' &&
            RegExp(r'^[A-Za-z0-9_]{1,15}$').hasMatch(user)
        ? user
        : null;
    return TweetLink(url: url, id: id, handle: handle);
  }
  return null;
}

/// Links in [text] to X posts, at most [max], in the order they appear.
/// The same post linked twice shows once.
List<TweetLink> tweetLinksIn(String text, {int max = 2}) {
  final out = <TweetLink>[];
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    final link = tweetLinkFor(url);
    if (link != null && !out.contains(link)) out.add(link);
    if (out.length >= max) break;
  }
  return out;
}

/// A photo, video or GIF attached to a post.
@immutable
class TweetMedia {
  final TweetMediaType type;

  /// The picture itself (photos), or the video's poster frame.
  final String imageUrl;

  /// An mp4 to play (videos and GIFs).
  final String? videoUrl;
  final int? width;
  final int? height;

  const TweetMedia({
    required this.type,
    required this.imageUrl,
    this.videoUrl,
    this.width,
    this.height,
  });

  double? get aspectRatio {
    final w = width, h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }
}

enum TweetMediaType { photo, video, gif }

@immutable
class TweetPollChoice {
  final String label;
  final int votes;
  final double percentage;

  const TweetPollChoice({
    required this.label,
    required this.votes,
    required this.percentage,
  });
}

@immutable
class TweetPoll {
  final List<TweetPollChoice> choices;
  final int totalVotes;
  final DateTime? endsAt;

  const TweetPoll({
    required this.choices,
    required this.totalVotes,
    this.endsAt,
  });
}

/// What a post says and shows, as FxTwitter (or vxTwitter) reported it.
@immutable
class Tweet {
  final String id;
  final Uri url;
  final String authorName;
  final String authorHandle;
  final String? avatarUrl;
  final bool verified;
  final String text;
  final DateTime? createdAt;
  final int? replies;
  final int? reposts;
  final int? likes;
  final int? views;
  final String? replyingTo;
  final bool sensitive;
  final List<TweetMedia> media;
  final TweetPoll? poll;

  /// The post this one quotes.
  final Tweet? quote;

  const Tweet({
    required this.id,
    required this.url,
    required this.authorName,
    required this.authorHandle,
    required this.text,
    this.avatarUrl,
    this.verified = false,
    this.createdAt,
    this.replies,
    this.reposts,
    this.likes,
    this.views,
    this.replyingTo,
    this.sensitive = false,
    this.media = const [],
    this.poll,
    this.quote,
  });

  /// Parses FxTwitter's `GET api.fxtwitter.com/status/<id>` answer (the
  /// `tweet` object). Null if it isn't a post.
  static Tweet? fromFxTwitter(Map<String, Object?> json) {
    final author = _map(json['author']);
    final id = _str(json['id']);
    if (author == null || id == null) return null;
    final handle = _str(author['screen_name']) ?? '';
    final media = <TweetMedia>[];
    for (final m in _list(_map(json['media'])?['all'])) {
      final item = _map(m);
      if (item == null) continue;
      final type = switch (_str(item['type'])) {
        'photo' => TweetMediaType.photo,
        'video' => TweetMediaType.video,
        'gif' => TweetMediaType.gif,
        _ => null,
      };
      if (type == null) continue;
      final url = _str(item['url']);
      final image = type == TweetMediaType.photo
          ? url
          : _str(item['thumbnail_url']);
      if (image == null) continue;
      media.add(
        TweetMedia(
          type: type,
          imageUrl: image,
          videoUrl: type == TweetMediaType.photo ? null : _bestMp4(item) ?? url,
          width: _int(item['width']),
          height: _int(item['height']),
        ),
      );
    }
    TweetPoll? poll;
    final p = _map(json['poll']);
    if (p != null) {
      final choices = [
        for (final c in _list(p['choices']))
          if (_map(c) case final c?)
            TweetPollChoice(
              label: _str(c['label']) ?? '',
              votes: _int(c['count']) ?? 0,
              percentage: _num(c['percentage'])?.toDouble() ?? 0,
            ),
      ];
      if (choices.isNotEmpty) {
        poll = TweetPoll(
          choices: choices,
          totalVotes: _int(p['total_votes']) ?? 0,
          endsAt: DateTime.tryParse(_str(p['ends_at']) ?? ''),
        );
      }
    }
    final quote = _map(json['quote']);
    final verification = _map(author['verification']);
    final ts = _int(json['created_timestamp']);
    return Tweet(
      id: id,
      url:
          Uri.tryParse(_str(json['url']) ?? '') ??
          Uri.https('x.com', '/$handle/status/$id'),
      authorName: _str(author['name']) ?? handle,
      authorHandle: handle,
      avatarUrl: _str(author['avatar_url']),
      verified: verification?['verified'] == true,
      text: _str(json['text']) ?? '',
      createdAt: ts == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true),
      replies: _int(json['replies']),
      reposts: _int(json['retweets']),
      likes: _int(json['likes']),
      views: _int(json['views']),
      replyingTo: _str(json['replying_to']),
      sensitive: json['possibly_sensitive'] == true,
      media: media,
      poll: poll,
      quote: quote == null ? null : fromFxTwitter(quote),
    );
  }

  /// Parses vxTwitter's `GET api.vxtwitter.com/<user>/status/<id>` answer,
  /// used when FxTwitter can't be reached.
  static Tweet? fromVxTwitter(Map<String, Object?> json) {
    final id = _str(json['tweetID']);
    final handle = _str(json['user_screen_name']);
    if (id == null || handle == null) return null;
    final media = <TweetMedia>[];
    for (final m in _list(json['media_extended'])) {
      final item = _map(m);
      if (item == null) continue;
      final type = switch (_str(item['type'])) {
        'image' => TweetMediaType.photo,
        'video' => TweetMediaType.video,
        'gif' => TweetMediaType.gif,
        _ => null,
      };
      final url = _str(item['url']);
      if (type == null || url == null) continue;
      final image = type == TweetMediaType.photo
          ? url
          : _str(item['thumbnail_url']);
      if (image == null) continue;
      final size = _map(item['size']);
      media.add(
        TweetMedia(
          type: type,
          imageUrl: image,
          videoUrl: type == TweetMediaType.photo ? null : url,
          width: _int(size?['width']),
          height: _int(size?['height']),
        ),
      );
    }
    final ts = _int(json['date_epoch']);
    final avatar = _str(json['user_profile_image_url']);
    final qrt = _map(json['qrt']);
    return Tweet(
      id: id,
      url:
          Uri.tryParse(_str(json['tweetURL']) ?? '') ??
          Uri.https('x.com', '/$handle/status/$id'),
      authorName: _str(json['user_name']) ?? handle,
      authorHandle: handle,
      // _normal is 48px; ask for the 200px one like FxTwitter gives.
      avatarUrl: avatar?.replaceFirst('_normal.', '_200x200.'),
      text: _stripMediaLinks(_str(json['text']) ?? ''),
      createdAt: ts == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true),
      replies: _int(json['replies']),
      reposts: _int(json['retweets']),
      likes: _int(json['likes']),
      replyingTo: _str(json['replyingTo']),
      sensitive: json['possibly_sensitive'] == true,
      media: media,
      quote: qrt == null ? null : fromVxTwitter(qrt),
    );
  }
}

/// The highest quality mp4 of a video that isn't huge (≤ ~2.5 Mbit/s).
String? _bestMp4(Map<String, Object?> item) {
  String? best;
  var bestRate = -1;
  for (final f in _list(item['variants'])) {
    final v = _map(f);
    if (v == null || _str(v['content_type']) != 'video/mp4') continue;
    final rate = _int(v['bitrate']) ?? 0;
    if (rate > 2600000) continue;
    if (rate > bestRate) {
      bestRate = rate;
      best = _str(v['url']);
    }
  }
  return best;
}

/// vxTwitter leaves the trailing t.co link to the post's own media in.
String _stripMediaLinks(String text) =>
    text.replaceAll(RegExp(r'\s*https://t\.co/\w+\s*$'), '').trim();

Map<String, Object?>? _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : null;
List<Object?> _list(Object? v) => v is List ? v : const [];
String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;
num? _num(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);
int? _int(Object? v) => _num(v)?.round();

/// Loads posts from FxTwitter (api.fxtwitter.com), falling back to
/// vxTwitter. Both are free, keyless services that read X for embeds, and
/// both allow cross-origin requests, so this works on web too. X's own API
/// needs a paid key, and its syndication endpoint blocks browsers.
/// Answers are kept for this run of the app.
class TweetCache {
  TweetCache._();

  static const _maxEntries = 200;
  static final _entries = <String, Future<Tweet?>>{};

  /// Swapped in tests.
  @visibleForTesting
  static http.Client Function() httpClient = http.Client.new;

  /// The post [link] points to, or null if it's deleted, private, or
  /// neither service can be reached. Never throws.
  static Future<Tweet?> load(TweetLink link) {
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
    return future;
  }

  static Future<Tweet?> _fetch(TweetLink link) async {
    final client = httpClient();
    var reachable = false;
    try {
      final handle = link.handle ?? 'i';
      try {
        final res = await client
            .get(Uri.https('api.fxtwitter.com', '/$handle/status/${link.id}'))
            .timeout(const Duration(seconds: 15));
        reachable = true;
        if (res.statusCode == 200) {
          final json = jsonDecode(utf8.decode(res.bodyBytes));
          final tweet = json is Map ? _map(json['tweet']) : null;
          if (tweet != null) return Tweet.fromFxTwitter(tweet);
        }
        // 404 (deleted/missing) and 401 (private) are final answers.
        if (res.statusCode == 404 || res.statusCode == 401) return null;
      } catch (_) {
        // Fall through to vxTwitter.
      }
      try {
        final res = await client
            .get(Uri.https('api.vxtwitter.com', '/$handle/status/${link.id}'))
            .timeout(const Duration(seconds: 15));
        reachable = true;
        if (res.statusCode == 200) {
          final json = jsonDecode(utf8.decode(res.bodyBytes));
          if (json is Map) return Tweet.fromVxTwitter(_map(json)!);
        }
      } catch (_) {}
      if (!reachable) _entries.remove(link.id); // offline: try again later
      return null;
    } finally {
      client.close();
    }
  }
}
