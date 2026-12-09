// Where the diagnostic log and the last crash are kept: files in the app's
// support folder on native platforms, memory and localStorage on web.
export 'log_store_io.dart' if (dart.library.js_interop) 'log_store_web.dart';
