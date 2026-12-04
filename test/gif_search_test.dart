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
