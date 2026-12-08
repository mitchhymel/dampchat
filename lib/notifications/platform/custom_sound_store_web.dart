import 'dart:convert';
import 'dart:typed_data';

/// Largest upload we accept. On web it is kept in local storage, which
/// browsers cap at about 5 MB per site.
const maxCustomSoundBytes = 1024 * 1024;

/// Turns the upload into a data: URL; that string is what gets stored.
Future<({String file, String? androidUri})> saveCustomSound(
  Uint8List bytes, {
  required String name,
  required String mimeType,
  required int version,
}) async =>
    (file: 'data:$mimeType;base64,${base64Encode(bytes)}', androidUri: null);

Future<void> deleteCustomSound({String? file, String? androidUri}) async {}
