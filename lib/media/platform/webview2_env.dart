import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;

Future<void>? _environment;

/// Sets up WebView2 once for the whole app, before the first webview
/// (YouTube player or X post) is created: its data goes in the app's own
/// folder, and videos may start without a click inside the webview (the
/// click was on our own play button). WebView2 only takes these settings
/// before any webview exists, so every webview must await this first.
Future<void> ensureWebView2Environment() => _environment ??= () async {
  final support = await getApplicationSupportDirectory();
  try {
    await win.WebviewController.initializeEnvironment(
      userDataPath: p.join(support.path, 'webview2'),
      additionalArguments: '--autoplay-policy=no-user-gesture-required',
    );
  } catch (_) {
    // Already set up.
  }
}();
