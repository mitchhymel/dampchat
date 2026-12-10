import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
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

/// A GIF from a search or trending page, from any [GifProvider].
class PickerGif {
  /// The provider's id for it (KLIPY slug, GIPHY id).
  final String slug;
  final String title;

  /// Small animated preview for the picker grid.
  final GifFile preview;

  /// First frame only, for the grid when autoplay is off.
  final GifFile? still;

  /// The preview as a .gif (when [preview] is another format, like WebP).
  final GifFile? previewGif;

  /// The GIF that gets sent.
  final GifFile gif;

  /// GIPHY's "sent" analytics URL, pinged when the GIF is sent.
  final Uri? onSent;

  const PickerGif({
    required this.slug,
    required this.title,
    required this.preview,
    required this.gif,
    this.still,
    this.previewGif,
    this.onSent,
  });

  /// Size keys from KLIPY's "GIF format sizes": hd, md, sm, xs.
  static GifFile? _pick(Map file, List<String> sizes, String format) {
    for (final s in sizes) {
      final f = GifFile.fromJson((file[s] as Map?)?[format]);
      if (f != null) return f;
    }
    return null;
  }

  /// Parses one item of a KLIPY page.
  static PickerGif? fromJson(Object? json) {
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
    return PickerGif(
      slug: json['slug']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      preview: preview,
      still: _pick(file, ['sm', 'xs', 'md'], 'jpg'),
      previewGif: _pick(file, ['sm', 'xs', 'md'], 'gif'),
      gif: gif,
    );
  }
}

class GifPage {
  final List<PickerGif> gifs;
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

/// The GIF search services the picker can use.
enum GifProviderId {
  klipy('KLIPY'),
  giphy('GIPHY');

  final String label;
  const GifProviderId(this.label);

  static GifProviderId fromName(String? name) =>
      values.firstWhere((v) => v.name == name, orElse: () => klipy);
}

/// A GIF search service: trending and search pages, plus the text its
/// rules require the picker to show.
abstract class GifProvider {
  GifProviderId get id;

  /// False when there's no API key to call it with.
  bool get configured;

  /// The search box placeholder.
  String get searchHint => 'Search ${id.label}';

  /// The attribution line under the results.
  String get attribution => 'Powered by ${id.label}';

  Future<GifPage> trending({int page = 1});

  Future<GifPage> search(String q, {int page = 1});

  /// Tells the provider a GIF was sent, which tunes its ranking. Best
  /// effort, never throws.
  Future<void> registerShare(PickerGif gif, {String? query});
}

/// KLIPY's GIF API (https://docs.klipy.com). Calls go straight from the
/// app, as KLIPY's integration rules require, and results are shown in the
/// order KLIPY returns them.
class KlipyClient extends GifProvider {
  static const _base = 'https://api.klipy.com/api/v1';

  final String apiKey;
  final http.Client _http;

  KlipyClient({this.apiKey = klipyApiKey, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  @override
  GifProviderId get id => GifProviderId.klipy;

  @override
  bool get configured => apiKey.isNotEmpty;

  /// The user's country (KLIPY wants ISO 3166 alpha-2), for local results.
  static String? get _locale =>
      ui.PlatformDispatcher.instance.locale.countryCode?.toLowerCase();

  @override
  Future<GifPage> trending({int page = 1, int perPage = 30}) =>
      _get('gifs/trending', {'page': '$page', 'per_page': '$perPage'});

  @override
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
          for (final item in list) ?PickerGif.fromJson(item),
      ],
      (data['current_page'] as num?)?.toInt() ?? 1,
      data['has_next'] == true,
    );
  }

  @override
  Future<void> registerShare(PickerGif gif, {String? query}) async {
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

/// GIPHY's GIF API (https://developers.giphy.com/docs/api), with the user's
/// own API key. Like KLIPY, it's called straight from the app and results
/// keep GIPHY's order. Beta keys allow 100 calls an hour.
class GiphyClient extends GifProvider {
  static const _base = 'https://api.giphy.com/v1/gifs';

  /// Where people create a GIPHY API key.
  static final dashboard = Uri.parse('https://developers.giphy.com/dashboard/');

  /// GIPHY's largest offsets for trending and search.
  static const _maxTrendingOffset = 499;
  static const _maxSearchOffset = 4999;

  final String apiKey;
  final http.Client _http;

  GiphyClient({required this.apiKey, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  @override
  GifProviderId get id => GifProviderId.giphy;

  @override
  bool get configured => apiKey.isNotEmpty;

  static String? get _lang =>
      ui.PlatformDispatcher.instance.locale.languageCode.toLowerCase();

  @override
  Future<GifPage> trending({int page = 1, int perPage = 30}) =>
      _get('trending', const {}, page, perPage, _maxTrendingOffset);

  @override
  Future<GifPage> search(String q, {int page = 1, int perPage = 30}) => _get(
    'search',
    {
      // GIPHY takes at most 50 characters.
      'q': q.length > 50 ? q.substring(0, 50) : q,
      'lang': ?_lang,
    },
    page,
    perPage,
    _maxSearchOffset,
  );

  Future<GifPage> _get(
    String path,
    Map<String, String> params,
    int page,
    int perPage,
    int maxOffset,
  ) async {
    if (!configured) {
      throw const GifSearchException('Add your GIPHY API key first.');
    }
    final offset = (page - 1) * perPage;
    final uri = Uri.parse('$_base/$path').replace(
      queryParameters: {
        'api_key': apiKey,
        ...params,
        'limit': '$perPage',
        'offset': '$offset',
      },
    );
    final res = await _http.get(uri);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const GifSearchException(
        "GIPHY didn't accept your API key. Check it in Settings › Media.",
      );
    }
    if (res.statusCode == 429) {
      throw const GifSearchException(
        "Your GIPHY key's limit is used up for now (beta keys allow 100 "
        'searches an hour). Try again later.',
      );
    }
    if (res.statusCode != 200) {
      throw GifSearchException('GIF search failed (${res.statusCode}).');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final list = body is Map ? body['data'] : null;
    if (list is! List) {
      throw const GifSearchException('GIF search returned nothing usable.');
    }
    final gifs = [for (final item in list) ?giphyGifFromJson(item)];
    final pagination = body['pagination'];
    int n(String k) =>
        pagination is Map ? (pagination[k] as num?)?.toInt() ?? 0 : 0;
    final total = n('total_count');
    final next = offset + list.length;
    return GifPage(
      gifs,
      page,
      list.isNotEmpty &&
          next <= maxOffset &&
          (total == 0 ? list.length >= perPage : next < total),
    );
  }

  @override
  Future<void> registerShare(PickerGif gif, {String? query}) async {
    final onSent = gif.onSent;
    if (onSent == null) return;
    try {
      // GIPHY's Action Register: append a timestamp and GET the URL.
      await _http.get(
        onSent.replace(
          queryParameters: {
            ...onSent.queryParameters,
            'ts': '${DateTime.now().millisecondsSinceEpoch}',
          },
        ),
      );
    } catch (e) {
      Logs().v('GIPHY sent analytics failed', e);
    }
  }
}

/// One rendition from a GIPHY `images` object. GIPHY sends sizes as
/// strings.
GifFile? _giphyFile(Object? json, {String key = 'url'}) {
  if (json is! Map) return null;
  final url = Uri.tryParse(json[key]?.toString() ?? '');
  if (url == null || !url.hasScheme) return null;
  int n(String k) => int.tryParse(json[k]?.toString() ?? '') ?? 0;
  return GifFile(
    url,
    n('width'),
    n('height'),
    n(key == 'webp' ? 'webp_size' : 'size'),
  );
}

/// Parses one item of a GIPHY page.
@visibleForTesting
PickerGif? giphyGifFromJson(Object? json) {
  if (json is! Map) return null;
  if (json['type'] != null && json['type'] != 'gif') return null;
  final images = json['images'];
  if (images is! Map) return null;
  final sent =
      _giphyFile(images['downsized_medium']) ??
      _giphyFile(images['downsized']) ??
      _giphyFile(images['original']);
  if (sent == null) return null;
  final preview =
      _giphyFile(images['fixed_width'], key: 'webp') ??
      _giphyFile(images['fixed_width']) ??
      sent;
  final onSent = Uri.tryParse(
    ((json['analytics'] as Map?)?['onsent'] as Map?)?['url']?.toString() ?? '',
  );
  return PickerGif(
    slug: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    preview: preview,
    still: _giphyFile(images['fixed_width_still']),
    previewGif: _giphyFile(images['fixed_width']),
    // GIPHY's media links carry tracking parameters; the GIF loads without
    // them, so messages get the plain link.
    gif: GifFile(
      Uri.https(sent.url.host, sent.url.path),
      sent.width,
      sent.height,
      sent.size,
    ),
    onSent: onSent != null && onSent.hasScheme ? onSent : null,
  );
}
