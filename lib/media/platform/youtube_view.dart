// The YouTube player inside the app: an iframe on web, the system webview
// (WebView2 on Windows) in native apps.
export 'youtube_view_api.dart';
export 'youtube_view_io.dart'
    if (dart.library.js_interop) 'youtube_view_web.dart';
