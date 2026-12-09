import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Whether this device can scan QR codes with its camera (phones).
bool get canScanQr =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// The bytes of a scanned code. Verification QR codes are binary, so the
/// raw bytes are used where the platform gives them.
Uint8List? qrBytes(Barcode code) {
  final raw = code.rawDecodedBytes;
  final bytes = switch (raw) {
    DecodedBarcodeBytes(:final bytes) => bytes,
    DecodedVisionBarcodeBytes(:final bytes) => bytes,
    null => null,
  };
  if (bytes != null && bytes.isNotEmpty) return bytes;
  final text = code.rawValue;
  if (text == null) return null;
  // Latin-1 keeps one byte per character, like the code's byte mode.
  return Uint8List.fromList(text.codeUnits.map((c) => c & 0xff).toList());
}

/// Full-screen camera that returns the bytes of the first Matrix
/// verification code it sees (they start with "MATRIX").
class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  static Future<Uint8List?> scan(BuildContext context) => Navigator.of(context)
      .push<Uint8List>(MaterialPageRoute(builder: (_) => const QrScanPage()));

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final code in capture.barcodes) {
      final bytes = qrBytes(code);
      if (bytes == null || bytes.length < 6) continue;
      if (String.fromCharCodes(bytes.sublist(0, 6)) != 'MATRIX') continue;
      _done = true;
      Navigator.of(context).pop(bytes);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan the code'),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Point the camera at the QR code on your other device.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
