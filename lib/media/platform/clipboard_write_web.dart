import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Native only.
Future<String> writeClipboardFile(Uint8List bytes, String name) =>
    throw UnsupportedError('Native only');

/// Puts a PNG on the clipboard with the async Clipboard API. Browsers only
/// take image/png there. Call it straight from the click handler, before
/// any await: Safari only allows the write during the click, so the
/// ClipboardItem is made now and given a promise of the bytes.
Future<void> writeWebClipboardPng(Future<Uint8List> png) async {
  final blob = png.then<web.Blob>(
    (bytes) =>
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'image/png')),
  );
  final items = JSObject()..setProperty('image/png'.toJS, blob.toJS);
  final item = web.ClipboardItem(items);
  await web.window.navigator.clipboard.write([item].toJS).toDart;
}
