// Turns decrypted video bytes into something video_player can open: a temp
// file on native platforms, a blob: URL on web.
export 'video_source_io.dart'
    if (dart.library.js_interop) 'video_source_web.dart';
