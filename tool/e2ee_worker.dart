// Source of web/e2ee.worker.dart.js, the web worker that encrypts and
// decrypts call media in the browser (LiveKit end-to-end encryption).
//
// It is dart_webrtc's worker, which supports the HKDF key derivation that
// Element Call uses (livekit_client's own copy only does PBKDF2). Rebuild
// it after upgrading dart_webrtc / livekit_client:
//
//   dart compile js tool/e2ee_worker.dart -o web/e2ee.worker.dart.js -O4
// ignore_for_file: implementation_imports
import 'package:dart_webrtc/src/e2ee.worker/e2ee.worker.dart' as worker;

void main() => worker.main();
