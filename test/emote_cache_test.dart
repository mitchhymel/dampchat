import 'dart:io';
import 'dart:typed_data';

import 'package:dampchat/emotes/emote_cache.dart';
import 'package:dampchat/settings/emote_cache_settings.dart';
import 'package:dampchat/storage/disk_cache_io.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/matrix_api_lite/generated/fixed_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('DiskCache', () {
    late Directory dir;
    late DiskCache cache;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('disk_cache_test');
      cache = DiskCache('t', maxBytes: 1000, maxFileBytes: 400);
      await cache.loadFrom(dir);
    });

    tearDown(() => dir.delete(recursive: true));

    test('counts files and bytes, and tells listeners', () async {
      var heard = 0;
      cache.addListener(() => heard++);
      await cache.write('mxc://a/1', Uint8List(100));
      await cache.write('mxc://a/2', Uint8List(50));
      expect(cache.count, 2);
      expect(cache.bytes, 150);
      expect(heard, 2);
      expect(await cache.read('mxc://a/2'), Uint8List(50));
    });

    test('skips files over the per-file cap', () async {
      await cache.write('mxc://a/big', Uint8List(401));
      expect(cache.has('mxc://a/big'), isFalse);
      expect(cache.count, 0);
    });

    test('survives a restart and clears', () async {
      await cache.write('mxc://a/1', Uint8List(10));
      final again = DiskCache('t', maxBytes: 1000, maxFileBytes: 400);
      await again.loadFrom(dir);
      expect(again.has('mxc://a/1'), isTrue);
      expect(again.count, 1);
      await again.clear();
      expect(again.count, 0);
      expect(again.bytes, 0);
    });
  });

  group('EmoteCache.download', () {
    setUp(() => EmoteCache.retryDelays = const [Duration.zero, Duration.zero]);

    test('retries a failed download', () async {
      var calls = 0;
      final bytes = await EmoteCache.download(() async {
        if (++calls < 3) throw const SocketException('offline');
        return Uint8List(3);
      });
      expect(bytes.length, 3);
      expect(calls, 3);
    });

    test('gives up after the last retry', () async {
      var calls = 0;
      await expectLater(
        EmoteCache.download(() async {
          calls++;
          throw const SocketException('offline');
        }),
        throwsA(isA<SocketException>()),
      );
      expect(calls, 3);
    });

    test('treats an empty file as a failure', () async {
      var calls = 0;
      final bytes = await EmoteCache.download(() async {
        return ++calls == 1 ? Uint8List(0) : Uint8List(2);
      });
      expect(bytes.length, 2);
    });

    test("doesn't retry missing media, but retries rate limits", () async {
      MatrixException error(int status) => MatrixException(
        http.Response('{"errcode":"M_X","error":"x"}', status),
      );
      var calls = 0;
      await expectLater(
        EmoteCache.download(() async {
          calls++;
          throw error(404);
        }),
        throwsA(isA<MatrixException>()),
      );
      expect(calls, 1);

      calls = 0;
      final bytes = await EmoteCache.download(() async {
        if (++calls == 1) throw error(429);
        return Uint8List(1);
      });
      expect(bytes.length, 1);
      expect(calls, 2);
    });
  });

  test('fetch finishes, saves to disk and reads back from it', () async {
    final dir = await Directory.systemTemp.createTemp('emote_fetch_test');
    addTearDown(() => dir.delete(recursive: true));
    await EmoteCache.disk.loadFrom(dir);
    final client = _FakeClient();
    final mxc = Uri.parse('mxc://example.org/cat');
    final bytes = await EmoteCache.fetch(
      client,
      mxc,
    ).timeout(const Duration(seconds: 5));
    expect(bytes, [1, 2, 3]);
    expect(client.downloads, 1);
    // Two at once share one request, and both finish.
    final both = await Future.wait([
      EmoteCache.fetch(client, Uri.parse('mxc://example.org/dog')),
      EmoteCache.fetch(client, Uri.parse('mxc://example.org/dog')),
    ]).timeout(const Duration(seconds: 5));
    expect(both, hasLength(2));
    expect(client.downloads, 2);
    // Let the unawaited disk write land, then it comes from disk.
    for (var i = 0; i < 50 && !EmoteCache.disk.has('$mxc'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(EmoteCache.disk.has('$mxc'), isTrue);
    final again = await EmoteCache.fetch(
      client,
      mxc,
    ).timeout(const Duration(seconds: 5));
    expect(again, [1, 2, 3]);
    expect(client.downloads, 2);
  });

  testWidgets('Settings shows size, progress, and the toggle', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('emote_settings_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await EmoteCache.disk.loadFrom(dir);
      await EmoteCache.disk.write('mxc://a/1', Uint8List(2048));
    });
    EmoteCache.progress.value = (done: 3, total: 10);
    addTearDown(() => EmoteCache.progress.value = null);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: const Scaffold(body: EmoteCacheSettings()),
      ),
    );
    expect(find.text('2.0 KB · 1 emoji'), findsOneWidget);
    expect(find.text('Downloading 3 of 10…'), findsOneWidget);
    expect(EmoteCache.prefetchEnabled.value, isTrue);
    await tester.tap(find.text('Download all custom emoji'));
    await tester.pump();
    expect(EmoteCache.prefetchEnabled.value, isFalse);
    EmoteCache.progress.value = null;
    await tester.pump();
    expect(find.textContaining('Downloading'), findsNothing);
  });
}

class _FakeClient extends Fake implements Client {
  var downloads = 0;

  @override
  Future<FileResponse> getContent(
    String serverName,
    String mediaId, {
    bool? allowRemote,
    int? timeoutMs,
    bool? allowRedirect,
  }) async {
    downloads++;
    return FileResponse(data: Uint8List.fromList([1, 2, 3]));
  }
}
