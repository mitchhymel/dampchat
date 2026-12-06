import 'dart:typed_data';

import 'package:dampchat/media/upload_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final uploadUrl = Uri.parse(
    'https://example.org/_matrix/media/v3/upload?filename=a.bin',
  );

  test('reports upload progress and sends the body unchanged', () async {
    final body = Uint8List.fromList(
      List.generate(200 * 1024 + 17, (i) => i % 251),
    );
    Uint8List? received;
    final client = ProgressHttpClient(
      MockClient((request) async {
        received = request.bodyBytes;
        expect(request.headers['content-type'], 'application/octet-stream');
        return http.Response('{"content_uri":"mxc://x/y"}', 200);
      }),
    );
    final seen = <UploadState>[];
    await UploadProgress.track('txn1', () async {
      UploadProgress.of('txn1')!
          .addListener(() => seen.add(UploadProgress.of('txn1')!.value));
      final request = http.Request('POST', uploadUrl)
        ..headers['content-type'] = 'application/octet-stream'
        ..bodyBytes = body;
      final response = await client.send(request);
      expect(response.statusCode, 200);
    });
    expect(received, body);
    expect(seen.first.sent, 0);
    expect(seen.last.sent, body.length);
    expect(seen.every((s) => s.total == body.length), isTrue);
    // 64 KB chunks: 0, then four steps.
    expect(seen.map((s) => s.sent), [0, 65536, 131072, 196608, body.length]);
    expect(UploadProgress.of('txn1'), isNull);
  });

  test('a second upload (the thumbnail) leaves a full bar alone', () async {
    final client = ProgressHttpClient(
      MockClient((request) async => http.Response('{}', 200)),
    );
    await UploadProgress.track('txn2', () async {
      final progress = UploadProgress.of('txn2')!;
      for (final size in [100000, 5000]) {
        await client.send(
          http.Request('POST', uploadUrl)..bodyBytes = Uint8List(size),
        );
      }
      expect(progress.value.sent, 100000);
      expect(progress.value.total, 100000);
    });
  });

  test('other requests and uploads outside a send pass through', () async {
    var calls = 0;
    final client = ProgressHttpClient(
      MockClient((request) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    await client.send(
      http.Request('POST', uploadUrl)..bodyBytes = Uint8List(10),
    );
    await UploadProgress.track('txn3', () async {
      await client.get(Uri.parse('https://example.org/_matrix/client/v3/sync'));
      expect(UploadProgress.of('txn3')!.value.started, isFalse);
    });
    expect(calls, 2);
  });
}
