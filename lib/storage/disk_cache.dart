// Files kept on disk under the app's support folder (native), each named
// by a hash of its key, trimmed least recently used first. Web keeps
// nothing and relies on the browser's own HTTP cache.
export 'disk_cache_io.dart' if (dart.library.js_interop) 'disk_cache_web.dart';
