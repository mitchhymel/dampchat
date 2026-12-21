import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../block_motion.dart';

const _channel = MethodChannel('dampchat/webview');

/// Keeps the pages [ctl] loads away from the motion sensors
/// ([blockMotionScript]). webview_flutter can't add a script that runs
/// before the page's own, so the app's native side does (MainActivity.kt,
/// AppDelegate.swift). Await it before loading a page. If it fails (an old
/// Android webview), the page still loads.
Future<void> blockMotion(wf.WebViewController ctl) async {
  final id = switch (ctl.platform) {
    final AndroidWebViewController c => c.webViewIdentifier,
    final WebKitWebViewController c => c.webViewIdentifier,
    _ => null,
  };
  if (id == null) return;
  try {
    await _channel.invokeMethod<void>('addStartScript', {
      'id': id,
      'script': blockMotionScript,
    });
  } catch (e) {
    debugPrint('Could not block motion sensors in a webview: $e');
  }
}

/// The same for WebView2 on Windows. Also pass [denySensors] to the
/// [win.Webview].
Future<void> blockMotionWindows(win.WebviewController ctl) =>
    ctl.addScriptToExecuteOnDocumentCreated(blockMotionScript);

/// Turns down a page's request for sensors without showing a prompt; other
/// requests keep WebView2's own handling.
win.WebviewPermissionDecision denySensors(
  String url,
  win.WebviewPermissionKind kind,
  bool isUserInitiated,
) => kind == win.WebviewPermissionKind.otherSensors
    ? win.WebviewPermissionDecision.deny
    : win.WebviewPermissionDecision.none;
