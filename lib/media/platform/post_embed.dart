// A site's own embedded post (X, Reddit) inside the app: an iframe on web,
// the system webview (WebView2 on Windows) in native apps.
export 'post_embed_io.dart' if (dart.library.js_interop) 'post_embed_web.dart';
