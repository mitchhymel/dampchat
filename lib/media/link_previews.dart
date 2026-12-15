import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

import '../formatting/links.dart';
import 'gif_links.dart';
import 'music_links.dart';
import 'post_embeds.dart';
import 'reddit_share.dart';
import 'youtube_links.dart';

/// Links in [text] that should get a website preview card: http(s) links
/// that aren't GIF, music or YouTube links (those have their own cards, or
/// stay plain links when their setting is off) and aren't Matrix links.
/// X, Reddit and Instagram post links (and Reddit share links) count as having their own card when
/// [xPosts] / [redditPosts] / [instagramPosts] are true (their Settings ›
/// Media switches), and get a website card otherwise. At most [max], in the order they appear, each
/// once.
List<Uri> previewLinksIn(
  String text, {
  int max = 2,
  bool xPosts = true,
  bool redditPosts = true,
  bool instagramPosts = true,
}) {
  final out = <Uri>[];
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    final uri = Uri.tryParse(url);
    if (uri == null || !wantsWebsitePreview(uri)) continue;
    if (postEmbedFor(
          uri.toString(),
          x: xPosts,
          reddit: redditPosts,
          instagram: instagramPosts,
        ) !=
        null) {
      continue;
    }
    // Reddit share links get Reddit's embed once the post is found.
    if (redditPosts && isRedditShareLink(uri.toString())) continue;
    if (!out.contains(uri)) out.add(uri);
    if (out.length >= max) break;
  }
  return out;
}

/// Whether [uri] is an ordinary website link (not one with its own card).
bool wantsWebsitePreview(Uri uri) {
  if (!(uri.isScheme('https') || uri.isScheme('http'))) return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty || host == 'matrix.to') return false;
  final url = uri.toString();
  return gifSourceFor(url) == null &&
      musicLinkFor(url) == null &&
      youtubeLinkFor(url) == null;
}

/// What a website says about itself (its Open Graph tags), as the user's
/// homeserver fetched it.
@immutable
class LinkPreview {
  final Uri url;
  final String? siteName;
  final String? title;
  final String? description;

  /// The page's image, already copied to the homeserver (an mxc:// URI).
  final Uri? image;
  final int? imageWidth;
  final int? imageHeight;

  const LinkPreview({
    required this.url,
    this.siteName,
    this.title,
    this.description,
    this.image,
    this.imageWidth,
    this.imageHeight,
  });

  /// A wide picture (an article's hero image, a product shot) shows big
  /// under the text; anything else (a logo, an icon) shows as a small
  /// square beside it.
  bool get largeImage {
    final w = imageWidth, h = imageHeight;
    if (image == null || w == null || h == null || h == 0) return false;
    return w >= 400 && w / h >= 1.3;
  }

  /// The text-like fields of the homeserver's answer. Null when there's
  /// nothing worth a card (no title and no description).
  static LinkPreview? fromResponse(Uri url, Map<String, Object?> json) {
    String? str(String key) {
      final v = json[key];
      if (v is! String) return null;
      final s = _clean(v);
      return s.isEmpty ? null : s;
    }

    int? integer(String key) {
      final v = json[key];
      if (v is int) return v;
      if (v is num) return v.round();
      if (v is String) return int.tryParse(v.trim());
      return null;
    }

    var title = str('og:title') ?? str('title');
    final description = str('og:description') ?? str('description');
    if (title == null && description == null) return null;
    final siteName = str('og:site_name');
    final imageUri = switch (json['og:image']) {
      final String s => Uri.tryParse(s),
      _ => null,
    };
    // Some pages repeat the URL as their title; that adds nothing.
    if (title != null && title == url.toString()) title = null;
    return LinkPreview(
      url: url,
      siteName: siteName,
      title: title,
      description: description,
      image: imageUri != null && imageUri.isScheme('mxc') ? imageUri : null,
      imageWidth: integer('og:image:width'),
      imageHeight: integer('og:image:height'),
    );
  }

  /// The site's name if it gave one, else its host without `www.`.
  String get siteLabel {
    final s = siteName;
    if (s != null) return s;
    final host = url.host;
    return host.startsWith('www.') ? host.substring(4) : host;
  }
}

/// Collapses runs of whitespace and trims, and caps very long text: some
/// pages put an entire article in og:description.
String _clean(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 500 ? '${t.substring(0, 500)}…' : t;
}

/// Asks the homeserver for previews (`GET /_matrix/client/v1/media/
/// preview_url`) and keeps the answers for this run of the app, so
/// scrolling back over a message doesn't ask again. The homeserver fetches
/// the page, not this device, so the site never sees the user's IP, and it
/// works on web where the browser would block reading other sites.
class LinkPreviewCache {
  LinkPreviewCache._();

  static const _maxEntries = 300;

  static final _entries = <String, Future<LinkPreview?>>{};

  /// The preview for [url], or null if the page has none or the homeserver
  /// can't (or won't) fetch it. Never throws.
  static Future<LinkPreview?> load(Client client, Uri url) {
    final key = '${client.clientName}|$url';
    final hit = _entries.remove(key);
    if (hit != null) {
      _entries[key] = hit;
      return hit;
    }
    final future = _fetch(client, url);
    _entries[key] = future;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return future;
  }

  static Future<LinkPreview?> _fetch(Client client, Uri url) async {
    try {
      final res = await client
          .getUrlPreview(url)
          .timeout(const Duration(seconds: 20));
      return LinkPreview.fromResponse(url, res.toJson());
    } on MatrixException {
      // Homeservers answer 404/502 for pages they can't preview, and 403
      // for addresses their admin blocks (local networks, by default).
      // Keep that answer for this run.
      return null;
    } catch (_) {
      // Offline, timed out, or previews turned off on the server: try
      // again next time the message is built.
      _entries.remove('${client.clientName}|$url');
      return null;
    }
  }
}
