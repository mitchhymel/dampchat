// Files copied to the clipboard (Explorer's Copy on Windows; files or a
// screenshot pasted in the browser), sent as attachments when pasted into
// the composer.
export 'platform/clipboard_files_io.dart'
    if (dart.library.js_interop) 'platform/clipboard_files_web.dart';
