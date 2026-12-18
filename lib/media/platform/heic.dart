// Turns HEIC/HEIF pictures into PNG where Flutter can't decode them
// (Windows and Linux). No-op on web, which has no decoder to call.
export 'heic_io.dart' if (dart.library.js_interop) 'heic_web.dart';
