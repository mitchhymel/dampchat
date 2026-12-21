import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../diagnostics/media_activity.dart';
import '../post_embeds.dart';
import 'block_motion_io.dart';
import 'webview2_env.dart';

Future<bool>? _supported;

/// Whether embedded posts can show here: Android, iOS and macOS have a
/// system webview; Windows needs the WebView2 runtime. Elsewhere (Linux)
/// post links get a website preview instead.
Future<bool> postEmbedSupported() => _supported ??= () async {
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

/// [post]'s embed page in a webview. Fills its parent; reports the height
/// the post needs through [onHeight], so the card can size itself to it.
/// Links in the post open in the browser. With [autoplay], videos in the
/// post start by themselves, muted.
class PostEmbedView extends StatelessWidget {
  final PostEmbed post;
  final bool dark;
  final bool autoplay;
  final ValueChanged<double> onHeight;
  final VoidCallback onFailed;

  const PostEmbedView({
    required this.post,
    required this.dark,
    required this.onHeight,
    required this.onFailed,
    this.autoplay = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) => WebEmbedView(
    src: post.embedUri(dark: dark),
    prefix: post.embedPrefix,
    autoplay: autoplay,
    onHeight: onHeight,
    onFailed: onFailed,
  );
}

/// A site's embed page [src] in a webview that fills its parent: WebView2
/// on Windows, the system webview elsewhere. Pages starting with [prefix]
/// stay in it; links to anything else open in the browser.
///
/// With [measure], the page's background is cleared, it can't scroll
/// itself, and its height goes to [onHeight] (embeds that grow to their
/// content, like posts). Without, the page keeps its own look and the
/// parent sets the size (players with a fixed size, like Spotify's).
/// [onLoaded] runs once the page has loaded, [onFailed] if it can't load.
/// [onNavigate] sees links that would leave [prefix] first; returning true
/// means it handled the link (it isn't opened in the browser). [onUrl]
/// gets every page address the webview goes to. With [autoplay] true,
/// videos in the page start by themselves, muted ([embedAutoplayScript]);
/// false, they only play once the user presses play, even if the page
/// would start them ([embedNoAutoplayScript]); null leaves the page as it
/// is (players).
class WebEmbedView extends StatelessWidget {
  final Uri src;
  final String prefix;
  final bool measure;
  final bool? autoplay;
  final ValueChanged<double>? onHeight;
  final VoidCallback? onLoaded;
  final VoidCallback onFailed;
  final bool Function(String url)? onNavigate;
  final ValueChanged<String>? onUrl;

  const WebEmbedView({
    required this.src,
    required this.prefix,
    required this.onFailed,
    this.measure = true,
    this.autoplay,
    this.onHeight,
    this.onLoaded,
    this.onNavigate,
    this.onUrl,
    super.key,
  });

  @override
  Widget build(BuildContext context) =>
      Platform.isWindows ? _WindowsEmbed(view: this) : _SystemEmbed(view: this);
}

/// The script that starts ([embedAutoplayScript]) or holds back
/// ([embedNoAutoplayScript]) videos for a [WebEmbedView.autoplay] value.
String? _playScript(bool? autoplay) => switch (autoplay) {
  true => embedAutoplayScript,
  false => embedNoAutoplayScript,
  null => null,
};

/// Which ways the page under the mouse can still scroll, from
/// [_scrollWatchScript]'s messages: `{s: 'ud'}` means up and down, `''`
/// neither. Null for any other message.
String? _scrollWays(Object? message) => switch (message) {
  {'s': final String s} => s,
  _ => null,
};

/// Watches what the mouse is over in an embed page and tells the app
/// whether it can scroll up and/or down there (a scrolling box under the
/// pointer, or the page itself), so the wheel scrolls the embed (like
/// Spotify's track list) instead of the chat behind it. Reports again
/// when the mouse moves, after scrolls and after wheel turns, only when
/// the answer changes.
const _scrollWatchScript = '''
(function(){
  if (window.__dampScroll) return; window.__dampScroll = true;
  var x = -1, y = -1, last = null;
  function ways(){
    if (x < 0) return '';
    var up = 0, down = 0, root = document.scrollingElement;
    for (var el = document.elementFromPoint(x, y); el && el.nodeType === 1; el = el.parentElement) {
      var room = el.scrollHeight - el.clientHeight;
      if (room <= 1) continue;
      var o = getComputedStyle(el).overflowY;
      if (el !== root && o !== 'auto' && o !== 'scroll' && o !== 'overlay') continue;
      if (el === root && o === 'hidden') continue;
      if (el.scrollTop > 0.5) up = 1;
      if (el.scrollTop < room - 1) down = 1;
    }
    return (up ? 'u' : '') + (down ? 'd' : '');
  }
  function report(){
    var w = ways();
    if (w === last) return; last = w;
    window.chrome && window.chrome.webview && window.chrome.webview.postMessage({s: w});
  }
  var queued = 0;
  function soon(){ if (queued) return; queued = 1; requestAnimationFrame(function(){ queued = 0; report(); }); }
  document.addEventListener('mousemove', function(e){ x = e.clientX; y = e.clientY; soon(); }, true);
  document.addEventListener('mouseleave', function(){ x = -1; soon(); }, true);
  document.addEventListener('scroll', soon, true);
  document.addEventListener('wheel', soon, {capture: true, passive: true});
})();
''';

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
  final WebEmbedView view;

  const _SystemEmbed({required this.view});

  @override
  State<_SystemEmbed> createState() => _SystemEmbedState();
}

class _SystemEmbedState extends State<_SystemEmbed> {
  late final wf.WebViewController _ctl;

  @override
  void initState() {
    super.initState();
    final view = widget.view;
    var params = const wf.PlatformWebViewControllerCreationParams();
    if (wf.WebViewPlatform.instance is WebKitWebViewPlatform) {
      // Players (Spotify) play in the card, not iOS's full-screen player.
      // With autoplay on, videos may also start without a tap.
      params = view.autoplay == true
          ? WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
              mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
            )
          : WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
            );
    }
    _ctl =
        wf.WebViewController.fromPlatformCreationParams(
            params,
            // Whole songs in Spotify's player (when signed in) are DRM protected:
            // let pages use the protected media id, nothing else (no camera or
            // microphone).
            onPermissionRequest: (r) {
              final onlyDrm =
                  r.types.isNotEmpty &&
                  r.types.every(
                    (t) =>
                        t ==
                        AndroidWebViewPermissionResourceType.protectedMediaId,
                  );
              onlyDrm ? r.grant() : r.deny();
            },
          )
          ..setJavaScriptMode(wf.JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent)
          ..addJavaScriptChannel(
            'DampEmbed',
            onMessageReceived: (m) {
              final h = _height(m.message);
              if (h != null && mounted) view.onHeight?.call(h);
            },
          )
          ..setNavigationDelegate(
            wf.NavigationDelegate(
              onNavigationRequest: (r) {
                if (!r.isMainFrame ||
                    r.url.startsWith(view.prefix) ||
                    r.url == 'about:blank') {
                  if (r.isMainFrame) view.onUrl?.call(r.url);
                  return wf.NavigationDecision.navigate;
                }
                // A link in the post (the author, the date, "Read replies"):
                // open it in the browser and keep the post here.
                if (!(view.onNavigate?.call(r.url) ?? false)) {
                  _openOutside(r.url);
                }
                return wf.NavigationDecision.prevent;
              },
              onUrlChange: (c) {
                final url = c.url;
                if (url != null && mounted) view.onUrl?.call(url);
              },
              onPageFinished: (_) {
                if (view.measure) {
                  _ctl.runJavaScript(embedMeasureScript('DampEmbed'));
                }
                final play = _playScript(view.autoplay);
                if (play != null) _ctl.runJavaScript(play);
                if (mounted) view.onLoaded?.call();
              },
              onWebResourceError: (e) {
                if (e.isForMainFrame ?? false) view.onFailed();
              },
            ),
          );
    final platform = _ctl.platform;
    if (view.autoplay == true && platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
    _load();
  }

  Future<void> _load() async {
    await blockMotion(_ctl);
    if (mounted) await _ctl.loadRequest(widget.view.src);
  }

  @override
  Widget build(BuildContext context) => wf.WebViewWidget(controller: _ctl);
}

// ---- Windows: WebView2 ----------------------------------------------------

class _WindowsEmbed extends StatefulWidget {
  final WebEmbedView view;

  const _WindowsEmbed({required this.view});

  @override
  State<_WindowsEmbed> createState() => _WindowsEmbedState();
}

class _WindowsEmbedState extends State<_WindowsEmbed> {
  final _ctl = win.WebviewController();
  final _activity = MediaActivityToken(ActiveMediaKind.webEmbed)..active = true;
  final _subs = <StreamSubscription<Object?>>[];
  bool _ready = false;
  bool _disposed = false;

  /// Which ways the page can scroll under the mouse ('u', 'd', both or
  /// neither), as the page last reported.
  String _canScroll = '';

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
      final view = widget.view;
      await blockMotionWindows(_ctl);
      await _ctl.addScriptToExecuteOnDocumentCreated(_scrollWatchScript);
      if (view.measure) {
        await _ctl.addScriptToExecuteOnDocumentCreated(
          embedMeasureScript(null),
        );
      }
      // WebView2 already lets videos start without a click
      // (ensureWebView2Environment), so with autoplay off a script stops
      // videos that start by themselves (Reddit's player does).
      final play = _playScript(view.autoplay);
      if (play != null) await _ctl.addScriptToExecuteOnDocumentCreated(play);
      _subs
        ..add(
          _ctl.webMessage.listen((m) {
            final ways = _scrollWays(m);
            if (ways != null) {
              _canScroll = ways;
              return;
            }
            final h = _height(m);
            if (h != null && mounted) view.onHeight?.call(h);
          }, onError: (_) {}),
        )
        ..add(
          _ctl.loadingState.listen((s) {
            if (s == win.LoadingState.navigationCompleted && mounted) {
              view.onLoaded?.call();
            }
          }),
        )
        ..add(
          _ctl.url.listen((url) {
            if (url.isNotEmpty && mounted) view.onUrl?.call(url);
            if (url.isEmpty ||
                url == 'about:blank' ||
                url.startsWith(view.prefix)) {
              return;
            }
            if (!(view.onNavigate?.call(url) ?? false)) _openOutside(url);
            _ctl.loadUrl(view.src.toString());
          }),
        )
        ..add(_ctl.onLoadError.listen((_) => view.onFailed()));
      await _ctl.loadUrl(view.src.toString());
      if (!_disposed && mounted) setState(() => _ready = true);
    } catch (_) {
      if (!_disposed && mounted) widget.view.onFailed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    _ctl.dispose();
    _activity.dispose();
    super.dispose();
  }

  /// The webview always gets the wheel. When the page can scroll that way
  /// under the mouse, the wheel is also claimed here, so the chat (or any
  /// other list) around the embed stays put. Once the page can't scroll
  /// further, the wheel scrolls the chat again.
  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final dy = e.scrollDelta.dy;
    final scrolls =
        (dy < 0 && _canScroll.contains('u')) ||
        (dy > 0 && _canScroll.contains('d'));
    if (!scrolls) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {});
  }

  @override
  Widget build(BuildContext context) => _ready
      ? Listener(
          onPointerSignal: _onPointerSignal,
          child: win.Webview(_ctl, permissionRequested: denySensors),
        )
      : const SizedBox.expand();
}

/// Clears the cookies of every in-app webview (embeds, players, the
/// Spotify sign-in), signing them out of the sites in them.
Future<void> clearWebViewCookies() async {
  if (Platform.isWindows) {
    if (!await postEmbedSupported()) return;
    await ensureWebView2Environment();
    final ctl = win.WebviewController();
    try {
      await ctl.initialize();
      await ctl.clearCookies();
    } finally {
      await ctl.dispose();
    }
    return;
  }
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    await wf.WebViewCookieManager().clearCookies();
  }
}
