import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../attachment_sender.dart';

/// The browser hands pasted files to [listenForPastedFiles] instead.
bool get clipboardFilesSupported => false;

Future<bool> clipboardHasFiles() async => false;

Future<List<AttachmentSource>> readClipboardFiles() async => const [];

/// Calls [onFiles] with the files of each paste into the page (copied
/// files, or a screenshot), unless the clipboard also holds text: copying
/// from Word or a web page adds a picture of it, and then text is meant.
/// When [onFiles] returns true the browser's own paste is stopped.
/// Returns a function that stops listening.
VoidCallback listenForPastedFiles(
  bool Function(List<AttachmentSource> files) onFiles,
) {
  void onPaste(web.ClipboardEvent event) {
    final data = event.clipboardData;
    if (data == null || data.files.length == 0) return;
    if (data.types.toDart.any((t) => t.toDart == 'text/plain')) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final files = <AttachmentSource>[];
    for (var i = 0; i < data.files.length; i++) {
      final file = data.files.item(i);
      if (file == null) continue;
      // Screenshots all arrive as image.png.
      final name = file.name == 'image.png' ? 'image-$stamp.png' : file.name;
      files.add(
        AttachmentSource(name, () async {
          final buffer = await file.arrayBuffer().toDart;
          return Uint8List.view(buffer.toDart);
        }, length: () async => file.size),
      );
    }
    if (files.isNotEmpty && onFiles(files)) event.preventDefault();
  }

  final listener = onPaste.toJS;
  web.document.addEventListener(
    'paste',
    listener,
    web.AddEventListenerOptions(capture: true),
  );
  return () => web.document.removeEventListener(
    'paste',
    listener,
    web.EventListenerOptions(capture: true),
  );
}

/// iOS only: see the IO version.
VoidCallback listenForKeyboardPaste(
  bool Function(List<AttachmentSource>? files) onPaste,
) => () {};
