// Small thumbnails of avatars kept on disk (native) so room and people
// icons show straight away after a cold start, without waiting for the
// network. Web relies on the browser's own HTTP cache and keeps nothing.
export 'avatar_disk_cache_io.dart'
    if (dart.library.js_interop) 'avatar_disk_cache_web.dart';
