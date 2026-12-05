// The music service's own player in an iframe, used on web where the
// browser won't let the app read the service's pages. Native builds show
// our own card instead, so the stub is never shown.
export 'music_embed_stub.dart'
    if (dart.library.js_interop) 'music_embed_web.dart';
