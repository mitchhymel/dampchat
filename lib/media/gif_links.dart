import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../formatting/links.dart';

/// Links in a message that point to a GIF: a URL ending in `.gif` (or
/// Imgur's `.gifv`), a Giphy page or media link, or a Tenor page.
/// At most [max], in the order they appear.
List<String> gifLinksIn(String text, {int max = 3}) {
  final out = <String>[];
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    if (gifSourceFor(url) != null && !out.contains(url)) out.add(url);
    if (out.length >= max) break;
  }
  return out;
}

/// Where to load the GIF that [link] points to.
sealed class GifSource {
  const GifSource();
}

/// The GIF itself is at [uri].
class DirectGif extends GifSource {
  final Uri uri;
  const DirectGif(this.uri);
}

/// [page] is a web page whose preview image is the GIF (Tenor).
class GifPage extends GifSource {
  final Uri page;
  const GifPage(this.page);
}

/// How to load the GIF [link] points to, or null if it isn't a GIF link.
GifSource? gifSourceFor(String link) {
  final uri = Uri.tryParse(link);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final path = uri.path;
  final lower = path.toLowerCase();
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();

  // Giphy pages: giphy.com/gifs/some-title-<id>, giphy.com/embed/<id>.
  if (host == 'giphy.com' || host == 'www.giphy.com') {
    if (segments.length >= 2 &&
        (segments[0] == 'gifs' ||
            segments[0] == 'embed' ||
            segments[0] == 'stickers')) {
      final id = segments[1].split('-').last;
      if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(id)) {
        return DirectGif(
          Uri.parse('https://media.giphy.com/media/$id/giphy.gif'),
        );
      }
    }
    return null;
  }
  // Giphy media in other formats (giphy.webp, giphy.mp4): ask for the GIF.
  // A .gif rendition (giphy-downsized-medium.gif from the picker) is used
  // as it is.
  if (host.endsWith('.giphy.com') &&
      segments.length >= 2 &&
      segments.first == 'media' &&
      lower.endsWith('.gif')) {
    return DirectGif(uri);
  }
  if (host.endsWith('.giphy.com') &&
      segments.length >= 2 &&
      segments.first == 'media' &&
      RegExp(r'\.(webp|mp4)$').hasMatch(lower)) {
    final dir = segments.sublist(0, segments.length - 1).join('/');
    return DirectGif(Uri.https(host, '/$dir/giphy.gif'));
  }
  // Tenor pages: tenor.com/view/some-title-gif-<id>.
  if ((host == 'tenor.com' || host == 'www.tenor.com') &&
      segments.length >= 2 &&
      segments.contains('view')) {
    return GifPage(uri);
  }
  if (lower.endsWith('.gifv')) {
    return DirectGif(uri.replace(path: path.substring(0, path.length - 1)));
  }
  if (lower.endsWith('.gif')) return DirectGif(uri);
  return null;
}

/// Largest linked GIF we download.
const maxLinkedGifBytes = 25 * 1024 * 1024;

/// Downloads linked GIFs, keeping recent ones in memory so scrolling back
/// doesn't fetch them again.
class GifLinkCache {
  GifLinkCache._();

  static const _maxBytes = 80 * 1024 * 1024;
  static final _entries = <String, Future<Uint8List>>{};
  static final _sizes = <String, int>{};
  static var _total = 0;
  static final _client = http.Client();

  static Future<Uint8List> load(String link) {
    final hit = _entries.remove(link);
    if (hit != null) {
      _entries[link] = hit;
      return hit;
    }
    final future = _fetch(link);
    _entries[link] = future;
    future.then(
      (bytes) {
        if (!_entries.containsKey(link)) return;
        _sizes[link] = bytes.length;
        _total += bytes.length;
        while (_total > _maxBytes && _entries.length > 1) {
          final oldest = _entries.keys.first;
          _entries.remove(oldest);
          _total -= _sizes.remove(oldest) ?? 0;
        }
      },
      onError: (_) {
        _entries.remove(link);
      },
    );
    return future;
  }

  static Future<Uint8List> _fetch(String link) async {
    final source = gifSourceFor(link);
    final Uri uri = switch (source) {
      DirectGif(:final uri) => uri,
      GifPage(:final page) => await _imageOfPage(page),
      null => throw ArgumentError('Not a GIF link: $link'),
    };
    return _download(uri);
  }

  static Future<Uint8List> _download(Uri uri) async {
    final res = await _client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', uri);
    }
    final type = res.headers['content-type'] ?? '';
    if (type.isNotEmpty && !type.startsWith('image/')) {
      throw http.ClientException('Not an image ($type)', uri);
    }
    final length = res.contentLength;
    if (length != null && length > maxLinkedGifBytes) {
      throw http.ClientException('Too big ($length bytes)', uri);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
      builder.add(chunk);
      if (builder.length > maxLinkedGifBytes) {
        throw http.ClientException('Too big', uri);
      }
    }
    return builder.takeBytes();
  }

  static final _ogImage = RegExp(
    r'''<meta[^>]+(?:property|name)=["'](?:og:image|twitter:image)["'][^>]*>''',
    caseSensitive: false,
  );
  static final _content = RegExp(
    r'''content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _tenorGif = RegExp(
    r'''https://media\d*\.tenor\.com/[^"'\s<>]+\.gif''',
  );

  /// The GIF a page like Tenor's shows in link previews. Browsers block
  /// reading other sites' pages, so on web these links stay links.
  static Future<Uri> _imageOfPage(Uri page) async {
    if (kIsWeb) throw UnsupportedError('Page lookups need a native app');
    final res = await _client
        .get(page, headers: {'User-Agent': 'Mozilla/5.0 (dampchat)'})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', page);
    }
    final html = res.body;
    for (final tag in _ogImage.allMatches(html)) {
      final url = _content.firstMatch(tag.group(0)!)?.group(1);
      if (url != null && url.toLowerCase().contains('.gif')) {
        return Uri.parse(url.replaceAll('&amp;', '&'));
      }
    }
    final any = _tenorGif.firstMatch(html)?.group(0);
    if (any != null) return Uri.parse(any);
    throw http.ClientException('No GIF on page', page);
  }
}
