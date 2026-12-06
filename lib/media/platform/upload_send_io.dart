import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Sends [request] with [body] through [inner] in chunks, calling
/// [onProgress] with the bytes handed to the socket so far.
Future<http.StreamedResponse> sendWithProgress(
  http.Client inner,
  http.BaseRequest request,
  Uint8List body,
  void Function(int sent) onProgress,
) => inner.send(_ProgressRequest(request, body, onProgress));

class _ProgressRequest extends http.BaseRequest {
  static const _chunk = 64 * 1024;

  final Uint8List body;
  final void Function(int sent) onProgress;

  _ProgressRequest(http.BaseRequest from, this.body, this.onProgress)
    : super(from.method, from.url) {
    headers.addAll(from.headers);
    contentLength = body.length;
    followRedirects = from.followRedirects;
    maxRedirects = from.maxRedirects;
    persistentConnection = from.persistentConnection;
  }

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(_chunks());
  }

  // An async* stream only runs on when the socket asks for more, so the
  // count follows what has actually been written.
  Stream<List<int>> _chunks() async* {
    for (var start = 0; start < body.length; start += _chunk) {
      final end = min(start + _chunk, body.length);
      yield Uint8List.sublistView(body, start, end);
      onProgress(end);
    }
  }
}
