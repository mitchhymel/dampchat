import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Writes [bytes] to `<temp>/clipboard/<name>`, replacing whatever an
/// earlier copy left there, and returns the file's path. On Android the
/// temp folder is the cache folder the clipboard FileProvider shares.
Future<String> writeClipboardFile(Uint8List bytes, String name) async {
  final dir = Directory(
    p.join((await getTemporaryDirectory()).path, 'clipboard'),
  );
  if (await dir.exists()) {
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      // A file another app still has open; leaving it is harmless.
    }
  }
  await dir.create(recursive: true);
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// Web only.
Future<void> writeWebClipboardPng(Future<Uint8List> png) =>
    throw UnsupportedError('Web only');
