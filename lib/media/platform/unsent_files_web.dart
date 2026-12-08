import 'dart:typed_data';

/// Web keeps no files on disk: unsent attachments live only in memory.
Future<void> saveUnsentFile(String txid, Uint8List bytes) async {}

Future<Uint8List?> loadUnsentFile(String txid) async => null;

Future<void> deleteUnsentFile(String txid) async {}
