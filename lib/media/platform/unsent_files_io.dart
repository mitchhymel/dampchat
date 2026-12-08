import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<File> _file(String txid) async {
  final dir = await getApplicationSupportDirectory();
  // Transaction ids are ours, but keep the name safe anyway.
  final safe = txid.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return File(
    '${dir.path}${Platform.pathSeparator}unsent'
    '${Platform.pathSeparator}$safe',
  );
}

/// Saves an attachment that failed to send so Retry works after a restart.
Future<void> saveUnsentFile(String txid, Uint8List bytes) async {
  final file = await _file(txid);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes, flush: true);
  // Clear out ones whose message is long gone (another account, say).
  final old = DateTime.now().subtract(const Duration(days: 14));
  await for (final f in file.parent.list()) {
    try {
      if (f is File && (await f.lastModified()).isBefore(old)) {
        await f.delete();
      }
    } catch (_) {}
  }
}

/// The saved bytes of a failed attachment, if any.
Future<Uint8List?> loadUnsentFile(String txid) async {
  final file = await _file(txid);
  if (!await file.exists()) return null;
  return file.readAsBytes();
}

/// Deletes a failed attachment's saved bytes once it's sent or deleted.
Future<void> deleteUnsentFile(String txid) async {
  final file = await _file(txid);
  if (await file.exists()) await file.delete();
}
