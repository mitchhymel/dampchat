import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Sends [request] with [body] using XMLHttpRequest, calling [onProgress]
/// from its upload progress events. [inner] isn't used: the browser
/// client buffers the body and reports no progress.
Future<http.StreamedResponse> sendWithProgress(
  http.Client inner,
  http.BaseRequest request,
  Uint8List body,
  void Function(int sent) onProgress, {
  Future<void>? abortTrigger,
}) {
  final completer = Completer<http.StreamedResponse>();
  final xhr = web.XMLHttpRequest()
    ..open(request.method, request.url.toString())
    ..responseType = 'arraybuffer';
  request.headers.forEach((k, v) => xhr.setRequestHeader(k, v));
  xhr.upload.addEventListener(
    'progress',
    ((web.ProgressEvent e) => onProgress(e.loaded)).toJS,
  );
  xhr.addEventListener(
    'load',
    ((web.Event _) {
      final response = xhr.response;
      final bytes = response == null
          ? Uint8List(0)
          : (response as JSArrayBuffer).toDart.asUint8List();
      completer.complete(
        http.StreamedResponse(
          Stream.value(bytes),
          xhr.status,
          contentLength: bytes.length,
          request: request,
          headers: _headers(xhr.getAllResponseHeaders()),
          reasonPhrase: xhr.statusText,
        ),
      );
    }).toJS,
  );
  void fail(web.Event _) {
    if (completer.isCompleted) return;
    completer.completeError(
      http.ClientException('XMLHttpRequest error.', request.url),
    );
  }

  xhr
    ..addEventListener('error', fail.toJS)
    ..addEventListener('abort', fail.toJS)
    ..send(body.toJS);
  abortTrigger?.whenComplete(() {
    if (!completer.isCompleted) xhr.abort();
  });
  return completer.future;
}

Map<String, String> _headers(String raw) {
  final out = <String, String>{};
  for (final line in raw.split('\r\n')) {
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    final name = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    out[name] = out.containsKey(name) ? '${out[name]}, $value' : value;
  }
  return out;
}
