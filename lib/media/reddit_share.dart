import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../formatting/links.dart';
import 'post_embeds.dart';

/// Whether [url] is a Reddit share link: what the Reddit app's Share button
/// copies, `reddit.com/r/<sub>/s/<code>` (or `/u/<user>/s/<code>` for a
/// post on someone's profile). It doesn't say which post it is: Reddit
/// redirects it to the post (or comment) when it's opened.
bool isRedditShareLink(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
    return false;
  }
  var host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  if (host != 'reddit.com' &&
      host != 'm.reddit.com' &&
      host != 'new.reddit.com') {
    return false;
  }
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  return segs.length == 4 &&
      const {'r', 'u', 'user'}.contains(segs[0].toLowerCase()) &&
      segs[2].toLowerCase() == 's' &&
      _shareCode.hasMatch(segs[3]);
}

final _shareCode = RegExp(r'^[A-Za-z0-9]{4,32}$');

/// Reddit share links in [text], at most [max], in the order they appear,
/// each once.
List<String> redditShareLinksIn(String text, {int max = 2}) {
  final out = <String>[];
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    if (isRedditShareLink(url) && !out.contains(url)) out.add(url);
    if (out.length >= max) break;
  }
  return out;
}

/// Finds the post a Reddit share link points at, so it can get Reddit's own
/// embed like a normal post link.
///
/// On Android, iOS, Windows, Linux and macOS the app asks Reddit itself
/// (without following the redirect, so only the share link's address is
/// fetched, not the post page). On web the browser won't show the redirect
/// to the app, so it asks the homeserver's link preview instead, whose
/// answer names the page it ended up on (`og:url`); that's also the second
/// try on other platforms.
///
/// A share link always points at the same post, so answers are kept on the
/// device (the last [_maxSaved]) and the post shows straight away next time.
class RedditShareResolver {
  RedditShareResolver._();

  static const _prefsKey = 'reddit.shareLinks';
  static const _maxSaved = 500;
  static const _maxHops = 5;

  /// Answers for this run of the app (null: not a post, or not found).
  static final _memory = <String, Future<String?>>{};

  /// Answers saved on the device: share link → post link.
  static Map<String, String>? _saved;
  static Future<Map<String, String>>? _loading;

  /// Swappable in tests.
  @visibleForTesting
  static http.Client httpClient = http.Client();

  /// Whether to ask Reddit directly (false on web, where the browser hides
  /// redirects). Swappable in tests.
  @visibleForTesting
  static bool askReddit = !kIsWeb;

  /// The answer for [shareUrl] if it's already known on this device, so a
  /// message built again shows the post without waiting a frame.
  static PostEmbed? known(String shareUrl) {
    final post = _saved?[shareUrl];
    return post == null ? null : redditPostFor(post);
  }

  /// The post [shareUrl] points at, as a Reddit post embed, or null if it
  /// can't be found (deleted, Reddit unreachable, not a post). Without
  /// [client] the homeserver isn't asked. Never throws.
  static Future<PostEmbed?> resolve(Client? client, String shareUrl) async {
    final saved = await _load();
    final hit = saved[shareUrl];
    if (hit != null) return redditPostFor(hit);
    final future = _memory.putIfAbsent(shareUrl, () => _find(client, shareUrl));
    final post = await future;
    return post == null ? null : redditPostFor(post);
  }

  @visibleForTesting
  static void reset() {
    _memory.clear();
    _saved = null;
    _loading = null;
    askReddit = !kIsWeb;
    httpClient = http.Client();
  }

  static Future<String?> _find(Client? client, String shareUrl) async {
    String? post;
    if (askReddit) post = await _followRedirects(shareUrl);
    if (client != null) post ??= await _askHomeserver(client, shareUrl);
    if (post == null) {
      // Maybe offline: let the next build try again rather than keeping
      // the miss for the whole run.
      Future.delayed(
        const Duration(minutes: 1),
        () => _memory.remove(shareUrl),
      );
      return null;
    }
    await _save(shareUrl, post);
    return post;
  }

  /// Follows the share link's redirects one at a time until one lands on a
  /// post link, without loading the post page itself.
  static Future<String?> _followRedirects(String shareUrl) async {
    var url = Uri.parse(shareUrl);
    for (var hop = 0; hop < _maxHops; hop++) {
      try {
        final req = http.Request('GET', url)
          ..followRedirects = false
          ..headers['User-Agent'] =
              // Reddit turns away requests that don't look like a browser.
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
          ..headers['Accept'] = 'text/html';
        final res = await httpClient
            .send(req)
            .timeout(const Duration(seconds: 10));
        final location = res.headers['location'];
        if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
          // Don't download the body of a redirect.
          unawaited(res.stream.drain<void>().catchError((_) {}));
          if (location == null) return null;
          final next = url.resolve(location);
          if (redditPostFor(next.toString()) != null) return next.toString();
          url = next;
          continue;
        }
        if (res.statusCode == 200) {
          // Some answers are the page itself rather than a redirect; it
          // names its own address.
          final body = await res.stream
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 10));
          return postLinkInPage(body);
        }
        unawaited(res.stream.drain<void>().catchError((_) {}));
        return null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// A Reddit post link the page names as its own address (`og:url`,
  /// `<link rel="canonical">`, or a `<shreddit-redirect href>`), or null.
  @visibleForTesting
  static String? postLinkInPage(String html) {
    final patterns = [
      RegExp(r'''<meta[^>]+property=["']og:url["'][^>]+content=["']([^"']+)'''),
      RegExp(r'''<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:url'''),
      RegExp(r'''<link[^>]+rel=["']canonical["'][^>]+href=["']([^"']+)'''),
      RegExp(r'''<shreddit-redirect[^>]+href=["']([^"']+)'''),
    ];
    for (final p in patterns) {
      for (final m in p.allMatches(html)) {
        var link = m.group(1)!.replaceAll('&amp;', '&');
        if (link.startsWith('/')) link = 'https://www.reddit.com$link';
        if (redditPostFor(link) != null) return link;
      }
    }
    return null;
  }

  static Future<String?> _askHomeserver(Client client, String shareUrl) async {
    try {
      final res = await client
          .getUrlPreview(Uri.parse(shareUrl))
          .timeout(const Duration(seconds: 20));
      final og = res.toJson()['og:url'];
      if (og is String && redditPostFor(og) != null) return og;
    } catch (_) {}
    return null;
  }

  static Future<Map<String, String>> _load() {
    final saved = _saved;
    if (saved != null) return Future.value(saved);
    return _loading ??= () async {
      final map = <String, String>{};
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_prefsKey);
        if (raw != null) {
          final json = jsonDecode(raw);
          if (json is Map) {
            for (final e in json.entries) {
              if (e.key is String && e.value is String) {
                map[e.key as String] = e.value as String;
              }
            }
          }
        }
      } catch (_) {}
      return _saved = map;
    }();
  }

  static Future<void> _save(String shareUrl, String post) async {
    final saved = await _load();
    saved.remove(shareUrl);
    saved[shareUrl] = post;
    while (saved.length > _maxSaved) {
      saved.remove(saved.keys.first);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(saved));
    } catch (_) {}
  }
}
