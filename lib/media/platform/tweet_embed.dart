// X's own embedded post (platform.twitter.com/embed/Tweet.html) inside the
// app: an iframe on web, the system webview (WebView2 on Windows) in native
// apps.
export 'tweet_embed_io.dart'
    if (dart.library.js_interop) 'tweet_embed_web.dart';
