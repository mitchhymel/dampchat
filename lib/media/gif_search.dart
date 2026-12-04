import 'dart:convert';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// The KLIPY app key, passed at build time:
/// `flutter run --dart-define=KLIPY_API_KEY=...`. Kept out of the repo.
const klipyApiKey = String.fromEnvironment('KLIPY_API_KEY');

/// One rendition of a GIF (a file in one size and format).
class GifFile {
  final Uri url;
  final int width;
  final int height;
  final int size;

  const GifFile(this.url, this.width, this.height, this.size);

  double get aspect => height == 0 ? 1 : width / height;

  static GifFile? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = Uri.tryParse(json['url']?.toString() ?? '');
    if (url == null || !url.hasScheme) return null;
    int n(String k) => (json[k] as num?)?.toInt() ?? 0;
    return GifFile(url, n('width'), n('height'), n('size'));
  }
}

/// A GIF from a KLIPY search or trending page.
class KlipyGif {
  final String slug;
  final String title;

  /// Small animated preview for the picker grid.
  final GifFile preview;

  /// First frame only, for the grid when autoplay is off.
  final GifFile? still;

  /// The GIF that gets sent.
  final GifFile gif;

  const KlipyGif({
    required this.slug,
    required this.title,
    required this.preview,
    required this.gif,
    this.still,
  });

  /// Size keys from KLIPY's "GIF format sizes": hd, md, sm, xs.
  static GifFile? _pick(Map file, List<String> sizes, String format) {
    for (final s in sizes) {
      final f = GifFile.fromJson((file[s] as Map?)?[format]);
      if (f != null) return f;
    }
    return null;
  }

  static KlipyGif? fromJson(Object? json) {
    if (json is! Map) return null;
    // Ads come back with type "ad"; dampchat doesn't turn ads on.
    if (json['type'] != null && json['type'] != 'gif') return null;
    final file = json['file'];
    if (file is! Map) return null;
    final gif = _pick(file, ['md', 'hd', 'sm'], 'gif');
    if (gif == null) return null;
    final preview =
        _pick(file, ['sm', 'xs', 'md'], 'webp') ??
        _pick(file, ['sm', 'xs', 'md'], 'gif') ??
        gif;
    return KlipyGif(
      slug: json['slug']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      preview: preview,
      still: _pick(file, ['sm', 'xs', 'md'], 'jpg'),
      gif: gif,
    );
  }
}

class GifPage {
  final List<KlipyGif> gifs;
  final int page;
  final bool hasNext;

  const GifPage(this.gifs, this.page, this.hasNext);
}

class GifSearchException implements Exception {
  final String message;
  const GifSearchException(this.message);
  @override
  String toString() => message;
}

/// KLIPY's GIF API (https://docs.klipy.com). Calls go straight from the
/// app, as KLIPY's integration rules require, and results are shown in the
/// order KLIPY returns them.
class KlipyClient {
  static const _base = 'https://api.klipy.com/api/v1';

  final String apiKey;
  final http.Client _http;

  KlipyClient({this.apiKey = klipyApiKey, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  bool get configured => apiKey.isNotEmpty;

  /// The user's country (KLIPY wants ISO 3166 alpha-2), for local results.
  static String? get _locale =>
      ui.PlatformDispatcher.instance.locale.countryCode?.toLowerCase();

  Future<GifPage> trending({int page = 1, int perPage = 30}) =>
      _get('gifs/trending', {'page': '$page', 'per_page': '$perPage'});

  Future<GifPage> search(String q, {int page = 1, int perPage = 30}) =>
      _get('gifs/search', {'q': q, 'page': '$page', 'per_page': '$perPage'});

  Future<GifPage> _get(String path, Map<String, String> params) async {
    if (!configured) {
      throw const GifSearchException('No KLIPY API key in this build.');
    }
    final uri = Uri.parse('$_base/$apiKey/$path')
        .replace(queryParameters: {...params, 'locale': ?_locale});
    final res = await _http.get(uri);
    if (res.statusCode == 429) {
      throw const GifSearchException(
        'Too many GIF searches for now. Try again in a bit.',
      );
    }
    if (res.statusCode != 200) {
      throw GifSearchException('GIF search failed (${res.statusCode}).');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final data = body is Map ? body['data'] : null;
    if (body is! Map || body['result'] != true || data is! Map) {
      throw const GifSearchException('GIF search returned nothing usable.');
    }
    final list = data['data'];
    return GifPage(
      [
        if (list is List)
          for (final item in list) ?KlipyGif.fromJson(item),
      ],
      (data['current_page'] as num?)?.toInt() ?? 1,
      data['has_next'] == true,
    );
  }

  /// Tells KLIPY a GIF was sent, which tunes its ranking. Best effort.
  Future<void> registerShare(KlipyGif gif, {String? query}) async {
    if (!configured || gif.slug.isEmpty) return;
    try {
      await _http.post(
        Uri.parse('$_base/$apiKey/gifs/share/${Uri.encodeComponent(gif.slug)}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'q': ?query}),
      );
    } catch (e) {
      Logs().v('KLIPY share trigger failed', e);
    }
  }
}
