import 'dart:js_interop';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';
import 'package:web/web.dart' as web;

/// Wraps [bytes] in a blob: URL so the browser's <video> element can play
/// decrypted media without it ever leaving the page.
Future<VideoPlayerController> videoControllerFromBytes(
  Uint8List bytes, {
  required String name,
  String? mimeType,
}) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType ?? 'video/mp4'),
  );
  final url = web.URL.createObjectURL(blob);
  return _BlobController(url);
}

class _BlobController extends VideoPlayerController {
  final String _url;

  _BlobController(this._url) : super.networkUrl(Uri.parse(_url));

  @override
  Future<void> dispose() async {
    await super.dispose();
    web.URL.revokeObjectURL(_url);
  }
}
