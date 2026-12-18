import 'dart:typed_data';

/// Web has no HEIC decoder to call, so pictures stay as they are (Safari
/// shows them, other browsers show "Can't show this image").
bool needsHeicConversion(Uint8List bytes) => false;

Future<Uint8List> heicToPng(Uint8List bytes) async => bytes;
