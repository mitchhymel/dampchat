import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;

import '../tweet_embed_html.dart';
import 'webview2_env.dart';

Future<bool>? _supported;

/// Whether X's embed can show here: Android, iOS and macOS have a system
/// webview; Windows needs the WebView2 runtime. Elsewhere (Linux) the app
/// draws the post itself.
Future<bool> tweetEmbedSupported() => _supported ??= () async {
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) return true;
  if (Platform.isWindows) {
    try {
      return await win.WebviewController.getWebViewVersion() != null;
    } catch (_) {}
  }
  return false;
}();

void _openOutside(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) return;
  launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// X's embedded post for [id] in a webview. Fills its parent; reports the
/// height the post needs through [onHeight], so the card can size itself
/// to it. Links in the post open in the browser.
class TweetEmbedView extends StatelessWidget {
  final String id;
  final bool dark;
  final ValueChanged<double> onHeight;
  final VoidCallback onFailed;

  const TweetEmbedView({
    required this.id,
    required this.dark,
    required this.onHeight,
    required this.onFailed,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final src = tweetEmbedUri(id, dark: dark);
    return Platform.isWindows
        ? _WindowsEmbed(src: src, onHeight: onHeight, onFailed: onFailed)
        : _SystemEmbed(src: src, onHeight: onHeight, onFailed: onFailed);
  }
}

double? _height(Object? message) {
  final h = switch (message) {
    {'h': final num h} => h,
    final String s => num.tryParse(s),
    _ => null,
  };
  return h == null || h <= 0 ? null : h.toDouble();
}

// ---- Android, iOS, macOS: webview_flutter ---------------------------------

class _SystemEmbed extends StatefulWidget {
  final Uri src;
  final ValueChanged<double> onHeight;
  final VoidCallback onFailed;

  const _SystemEmbed({
    required this.src,
    required this.onHeight,
    required this.onFailed,
  });

  @override
  State<_SystemEmbed> createState() => _SystemEmbedState();
}

class _SystemEmbedState extends State<_SystemEmbed> {
  late final wf.WebViewController _ctl;

  @override
  void initState() {
    super.initState();
    _ctl = wf.WebViewController()
      ..setJavaScriptMode(wf.JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'DampTweet',
        onMessageReceived: (m) {
          final h = _height(m.message);
          if (h != null && mounted) widget.onHeight(h);
        },
      )
      ..setNavigationDelegate(
        wf.NavigationDelegate(
          onNavigationRequest: (r) {
            if (!r.isMainFrame || r.url.startsWith(tweetEmbedPrefix)) {
              return wf.NavigationDecision.navigate;
            }
            // A link in the post (the author, the date, "Read replies"):
            // open it in the browser and keep the post here.
            _openOutside(r.url);
            return wf.NavigationDecision.prevent;
          },
          onPageFinished: (_) =>
              _ctl.runJavaScript(tweetEmbedMeasureScript('DampTweet')),
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) widget.onFailed();
          },
        ),
      )
      ..loadRequest(widget.src);
  }

  @override
  Widget build(BuildContext context) => wf.WebViewWidget(controller: _ctl);
}

// ---- Windows: WebView2 ----------------------------------------------------

class _WindowsEmbed extends StatefulWidget {
  final Uri src;
  final ValueChanged<double> onHeight;
  final VoidCallback onFailed;

  const _WindowsEmbed({
    required this.src,
    required this.onHeight,
    required this.onFailed,
  });

  @override
  State<_WindowsEmbed> createState() => _WindowsEmbedState();
}

class _WindowsEmbedState extends State<_WindowsEmbed> {
  final _ctl = win.WebviewController();
  final _subs = <StreamSubscription<Object?>>[];
  bool _ready = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await ensureWebView2Environment();
      if (_disposed) return;
      await _ctl.initialize();
      if (_disposed) return;
      await _ctl.setBackgroundColor(Colors.transparent);
      // "target=_blank" links load here instead of a new window, where the
      // url listener below sends them to the browser.
      await _ctl.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.sameWindow);
      await _ctl.setDefaultContextMenusEnabled(false);
      await _ctl.setZoomControlEnabled(false);
      await _ctl.addScriptToExecuteOnDocumentCreated(
        tweetEmbedMeasureScript(null),
      );
      _subs
        ..add(
          _ctl.webMessage.listen((m) {
            final h = _height(m);
            if (h != null && mounted) widget.onHeight(h);
          }, onError: (_) {}),
        )
        ..add(
          _ctl.url.listen((url) {
            if (url.isEmpty ||
                url == 'about:blank' ||
                url.startsWith(tweetEmbedPrefix)) {
              return;
            }
            _openOutside(url);
            _ctl.loadUrl(widget.src.toString());
          }),
        )
        ..add(_ctl.onLoadError.listen((_) => widget.onFailed()));
      await _ctl.loadUrl(widget.src.toString());
      if (!_disposed && mounted) setState(() => _ready = true);
    } catch (_) {
      if (!_disposed && mounted) widget.onFailed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? win.Webview(_ctl) : const SizedBox.expand();
}
