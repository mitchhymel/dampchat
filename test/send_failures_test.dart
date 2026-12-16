import 'dart:async';

import 'package:dampchat/messages/send_failures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

void main() {
  test('too big for the server cannot be retried', () {
    final f = describeSendError(FileTooBigMatrixException(32000000, 20000000));
    expect(f.canRetry, isFalse);
    expect(f.reason, contains('bigger than this server allows'));
  });

  test('a proxy 413 says too large', () {
    final f = describeSendError(Exception('x'), uploadStatus: 413);
    expect(f.canRetry, isFalse);
    expect(f.reason, contains('too large'));
  });

  test('rate limits can be retried', () {
    final f = describeSendError(
      MatrixException.fromJson({'errcode': 'M_LIMIT_EXCEEDED', 'error': ''}),
    );
    expect(f.canRetry, isTrue);
    expect(f.reason, contains('too fast'));
  });

  test("forbidden explains why", () {
    final f = describeSendError(
      MatrixException.fromJson({'errcode': 'M_FORBIDDEN', 'error': 'nope'}),
    );
    expect(f.reason, contains("aren't allowed"));
  });

  test('network errors say it will be sent again', () {
    for (final e in [http.ClientException('down'), TimeoutException('slow')]) {
      final f = describeSendError(e);
      expect(f.reason, contains("Couldn't reach the server"));
      expect(f.transient, isTrue);
    }
  });

  test('upload 5xx is a server problem', () {
    expect(
      describeSendError(Exception('x'), uploadStatus: 502).reason,
      contains('HTTP 502'),
    );
  });
}
