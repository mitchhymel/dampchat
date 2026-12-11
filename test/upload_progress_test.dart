import 'dart:async';
import 'dart:convert';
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

  group('cancel', () {
    test(
      'aborts the upload in flight and answers with a Matrix error',
      () async {
        final started = Completer<void>();
        var aborted = false;
        final client = ProgressHttpClient(
          _HangingClient(
            onStart: started.complete,
            onAbort: () => aborted = true,
          ),
        );
        await UploadProgress.track('c1', () async {
          final pending = client.send(
            http.Request('POST', uploadUrl)..bodyBytes = Uint8List(1000),
          );
          await started.future;
          UploadProgress.cancel('c1');
          expect(UploadProgress.of('c1')!.value.cancelling, isTrue);
          final response = await pending;
          expect(response.statusCode, 400);
          final json = jsonDecode(await response.stream.bytesToString());
          expect(json['errcode'], cancelledUploadErrcode);
        });
        expect(aborted, isTrue);
        expect(UploadProgress.takeCancelled('c1'), isTrue);
        expect(UploadProgress.takeCancelled('c1'), isFalse);
      },
    );

    test(
      'refuses later uploads (retries, thumbnail) without sending them',
      () async {
        var calls = 0;
        final client = ProgressHttpClient(
          MockClient((request) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        await UploadProgress.track('c2', () async {
          UploadProgress.cancel('c2');
          final response = await client.send(
            http.Request('POST', uploadUrl)..bodyBytes = Uint8List(10),
          );
          expect(response.statusCode, 400);
        });
        expect(calls, 0);
        expect(UploadProgress.takeCancelled('c2'), isTrue);
      },
    );

    test('does nothing once the file is up', () async {
      final client = ProgressHttpClient(
        MockClient((request) async => http.Response('{}', 200)),
      );
      await UploadProgress.track('c3', () async {
        await client.send(
          http.Request('POST', uploadUrl)..bodyBytes = Uint8List(10),
        );
        expect(UploadProgress.of('c3')!.value.uploaded, isTrue);
        UploadProgress.cancel('c3');
        expect(UploadProgress.of('c3')!.value.cancelling, isFalse);
      });
      expect(UploadProgress.takeCancelled('c3'), isFalse);
    });
  });
}

/// Starts reading the upload, then waits until the request is aborted.
class _HangingClient extends http.BaseClient {
  final void Function() onStart;
  final void Function() onAbort;

  _HangingClient({required this.onStart, required this.onAbort});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final trigger = request is http.Abortable ? request.abortTrigger : null;
    request.finalize().listen((_) {});
    onStart();
    if (trigger == null) throw StateError('Not abortable');
    await trigger;
    onAbort();
    throw http.RequestAbortedException(request.url);
  }
}
