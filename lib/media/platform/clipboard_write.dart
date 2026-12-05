// Platform pieces of copying an image to the clipboard: a temp file on
// native platforms (Windows file drops, Android content URIs), the async
// Clipboard API on web.
export 'clipboard_write_io.dart'
    if (dart.library.js_interop) 'clipboard_write_web.dart';
