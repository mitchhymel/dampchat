// Keeps the bytes of attachments that failed to send on disk (native) so
// they can be retried after the app restarts. Web keeps nothing.
export 'unsent_files_io.dart'
    if (dart.library.js_interop) 'unsent_files_web.dart';
