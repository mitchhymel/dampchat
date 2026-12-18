import 'dart:io';
import 'dart:typed_data';

import 'package:heic_native/heic_native.dart';

import 'heic_brands.dart';

/// Whether [bytes] is a HEIC/HEIF picture this platform's Flutter can't
/// decode by itself. Android, iOS and macOS decode HEIC natively; Windows
/// and Linux don't, so there it goes through libheif first.
bool needsHeicConversion(Uint8List bytes) =>
    (Platform.isWindows || Platform.isLinux) && isHeif(bytes);

/// Decodes a HEIC/HEIF picture to PNG with libheif (bundled by heic_native).
/// libheif reads from a file, so the bytes pass through a temp file that's
/// deleted straight after.
Future<Uint8List> heicToPng(Uint8List bytes) async {
  final dir = await Directory.systemTemp.createTemp('dampchat_heic');
  try {
    final input = File('${dir.path}${Platform.pathSeparator}in.heic');
    await input.writeAsBytes(bytes, flush: true);
    // Fastest PNG compression: the result only lives in memory to be shown.
    return await HeicNative.convertToBytes(
      input.path,
      compressionLevel: 1,
      preserveMetadata: false,
    );
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}
