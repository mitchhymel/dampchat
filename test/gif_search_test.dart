import 'dart:convert';

import 'package:dampchat/media/gif_links.dart';
import 'package:dampchat/media/gif_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, Object?> _file(String size, String fmt) => {
  'url': 'https://static.klipy.com/ii/x/$size.$fmt',
  'width': 200,
  'height': 100,
  'size': 1000,
};

Map<String, Object?> _item(String slug, {String type = 'gif'}) => {
  'id': 1,
  'slug': slug,
  'title': 'Hello',
  'type': type,
  'file': {
    for (final s in ['hd', 'md', 'sm', 'xs'])
      s: {
        for (final f in ['gif', 'webp', 'jpg', 'mp4']) f: _file(s, f),
      },
  },
};

void main() {
  _giphyTests();

  test('parses a KLIPY page and skips non-GIF items', () async {
    late Uri requested;
    final klipy = KlipyClient(
      apiKey: 'KEY',
      httpClient: MockClient((req) async {
        requested = req.url;
        return http.Response(
          jsonEncode({
            'result': true,
            'data': {
              'data': [_item('a'), _item('ad', type: 'ad'), _item('b')],
              'current_page': 2,
              'per_page': 30,
              'has_next': true,
            },
          }),
          200,
        );
      }),
    );
    final page = await klipy.search('hi there', page: 2);
    expect(requested.path, '/api/v1/KEY/gifs/search');
    expect(requested.queryParameters['q'], 'hi there');
    expect(requested.queryParameters['page'], '2');
    expect(page.gifs.map((g) => g.slug), ['a', 'b']);
    expect(page.page, 2);
    expect(page.hasNext, isTrue);
    final gif = page.gifs.first;
    expect(gif.gif.url.toString(), 'https://static.klipy.com/ii/x/md.gif');
    expect(gif.preview.url.toString(), 'https://static.klipy.com/ii/x/sm.webp');
    expect(gif.still?.url.toString(), 'https://static.klipy.com/ii/x/sm.jpg');
    expect(gif.gif.aspect, 2);
  });

  test('sent links are shown inline as GIFs', () {
    expect(
      gifSourceFor('https://static.klipy.com/ii/abc/14/af/um0L4dFH.gif'),
      isNotNull,
    );
  });

  test('rate limit and missing key give readable errors', () async {
    final limited = KlipyClient(
      apiKey: 'KEY',
      httpClient: MockClient((_) async => http.Response('', 429)),
    );
    expect(
      limited.trending(),
      throwsA(
        isA<GifSearchException>().having(
          (e) => e.message,
          'message',
          contains('Too many'),
        ),
      ),
    );
    expect(
      KlipyClient(apiKey: '').trending(),
      throwsA(isA<GifSearchException>()),
    );
  });
}

Map<String, Object?> _giphyItem(String id) => {
  'type': 'gif',
  'id': id,
  'title': 'Wave',
  'images': {
    'fixed_width': {
      'url': 'https://media1.giphy.com/media/v1.Y2lk/$id/200w.gif?cid=x',
      'width': '200',
      'height': '100',
      'size': '5000',
      'webp': 'https://media1.giphy.com/media/v1.Y2lk/$id/200w.webp?cid=x',
      'webp_size': '3000',
    },
    'fixed_width_still': {
      'url': 'https://media1.giphy.com/media/v1.Y2lk/$id/200w_s.gif?cid=x',
      'width': '200',
      'height': '100',
    },
    'downsized_medium': {
      'url':
          'https://media1.giphy.com/media/v1.Y2lk/$id/giphy-downsized-medium.gif?cid=x&rid=y',
      'width': '480',
      'height': '240',
      'size': '900000',
    },
  },
  'analytics': {
    'onsent': {'url': 'https://giphy-analytics.giphy.com/v2/pingback?ey=1'},
  },
};

void _giphyTests() {
  test('parses a GIPHY page, sends the plain downsized link', () async {
    late Uri requested;
    final giphy = GiphyClient(
      apiKey: 'KEY',
      httpClient: MockClient((req) async {
        requested = req.url;
        return http.Response(
          jsonEncode({
            'data': [_giphyItem('a'), _giphyItem('b')],
            'pagination': {'total_count': 100, 'count': 2, 'offset': 30},
            'meta': {'status': 200},
          }),
          200,
        );
      }),
    );
    final page = await giphy.search('hi', page: 2);
    expect(requested.host, 'api.giphy.com');
    expect(requested.path, '/v1/gifs/search');
    expect(requested.queryParameters['api_key'], 'KEY');
    expect(requested.queryParameters['offset'], '30');
    expect(page.gifs.map((g) => g.slug), ['a', 'b']);
    expect(page.hasNext, isTrue);
    final gif = page.gifs.first;
    expect(
      gif.gif.url.toString(),
      'https://media1.giphy.com/media/v1.Y2lk/a/giphy-downsized-medium.gif',
    );
    expect(gif.preview.url.path, endsWith('200w.webp'));
    expect(gif.still?.url.path, endsWith('200w_s.gif'));
    expect(gif.gif.aspect, 2);
    expect(gif.onSent, isNotNull);
    // Shown inline as that same GIF.
    final source = gifSourceFor(gif.gif.url.toString());
    expect(source, isA<DirectGif>());
    expect((source as DirectGif).uri, gif.gif.url);
  });

  test('GIPHY bad key and missing key give readable errors', () async {
    final bad = GiphyClient(
      apiKey: 'KEY',
      httpClient: MockClient((_) async => http.Response('', 401)),
    );
    expect(
      bad.trending(),
      throwsA(
        isA<GifSearchException>().having(
          (e) => e.message,
          'message',
          contains('API key'),
        ),
      ),
    );
    expect(GiphyClient(apiKey: '').configured, isFalse);
    expect(
      GiphyClient(apiKey: '').search('x'),
      throwsA(isA<GifSearchException>()),
    );
  });

  test('GIPHY trending stops at its offset limit', () async {
    final giphy = GiphyClient(
      apiKey: 'KEY',
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'data': [for (var i = 0; i < 30; i++) _giphyItem('g$i')],
            'pagination': {'total_count': 5000, 'count': 30, 'offset': 480},
          }),
          200,
        ),
      ),
    );
    // Page 17 starts at offset 480; the next would be past 499.
    final page = await giphy.trending(page: 17);
    expect(page.hasNext, isFalse);
  });
}
