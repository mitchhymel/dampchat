import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../diagnostics/media_activity.dart';
import '../youtube_links.dart';
import '../youtube_player_html.dart';
import 'block_motion_io.dart';
import 'webview2_env.dart';
import 'youtube_view_api.dart';

Future<YoutubeInlineSupport>? _support;

/// Android, iOS and macOS have a system webview. Windows needs Microsoft's
/// WebView2 runtime, which ships with Windows 11 and current Windows 10;
/// without it (and on Linux) videos open in the browser.
Future<YoutubeInlineSupport> youtubeInlineSupport() => _support ??= () async {
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    return YoutubeInlineSupport.webview;
  }
  if (Platform.isWindows) {
    try {
      final version = await win.WebviewController.getWebViewVersion();
      if (version != null) return YoutubeInlineSupport.webview;
    } catch (_) {}
  }
  return YoutubeInlineSupport.none;
}();

/// The YouTube player: our small page (youtube_player_html.dart) hosting
/// YouTube's iframe, in a webview. Fills its parent.
class YoutubeView extends StatelessWidget {
  final YoutubeLink link;
  final Duration start;
  final bool autoplay;

  /// Starts with the sound off (videos that start by themselves).
  final bool muted;
  final ValueChanged<YoutubePlayerHandle>? onCreated;

  const YoutubeView({
    required this.link,
    this.start = Duration.zero,
    this.autoplay = true,
    this.muted = false,
    this.onCreated,
    super.key,
  });

  Uri get _src => link.embedUri(
    start: start,
    autoplay: autoplay,
    muted: muted,
    origin: playerOrigin,
  );

  @override
  Widget build(BuildContext context) => Platform.isWindows
      ? _WindowsPlayer(src: _src, onCreated: onCreated)
      : _SystemWebViewPlayer(src: _src, onCreated: onCreated);
}

double? _seconds(Object? result) => switch (result) {
  num n => n.toDouble(),
  _ => double.tryParse('$result'.replaceAll('"', '')),
};

bool _isTrue(Object? result) => result == true || '$result' == 'true';

void _openOutside(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) return;
  launchUrl(uri, mode: LaunchMode.externalApplication);
}

// ---- Android, iOS, macOS: webview_flutter ---------------------------------

class _SystemWebViewPlayer extends StatefulWidget {
  final Uri src;
  final ValueChanged<YoutubePlayerHandle>? onCreated;

  const _SystemWebViewPlayer({required this.src, this.onCreated});

  @override
  State<_SystemWebViewPlayer> createState() => _SystemWebViewPlayerState();
}

class _SystemWebViewPlayerState extends State<_SystemWebViewPlayer>
    implements YoutubePlayerHandle {
  late final wf.WebViewController _ctl;

  @override
  void initState() {
    super.initState();
    var params = const wf.PlatformWebViewControllerCreationParams();
    if (wf.WebViewPlatform.instance is WebKitWebViewPlatform) {
      // Play in the card instead of iOS's own full-screen player, and
      // without a second tap inside the video.
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    }
    _ctl = wf.WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(wf.JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        wf.NavigationDelegate(
          onNavigationRequest: (r) {
            // The player itself loads in a frame; anything that would
            // replace our page (YouTube's logo, "Watch on YouTube") goes to
            // the browser instead.
            if (!r.isMainFrame ||
                r.url.startsWith(playerOrigin) ||
                r.url == 'about:blank') {
              return wf.NavigationDecision.navigate;
            }
            _openOutside(r.url);
            return wf.NavigationDecision.prevent;
          },
        ),
      );
    final platform = _ctl.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
    _load();
    widget.onCreated?.call(this);
  }

  Future<void> _load() async {
    await blockMotion(_ctl);
    if (!mounted) return;
    await _ctl.loadHtmlString(
      youtubePlayerHtml(src: widget.src),
      baseUrl: '$playerOrigin/',
    );
  }

  @override
  Future<Duration?> position() async {
    try {
      final s = _seconds(await _ctl.runJavaScriptReturningResult('dcTime()'));
      return s == null ? null : Duration(milliseconds: (s * 1000).round());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> isPlaying() async {
    try {
      return _isTrue(await _ctl.runJavaScriptReturningResult('dcPlaying()'));
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => wf.WebViewWidget(controller: _ctl);
}

// ---- Windows: WebView2 ----------------------------------------------------

Future<String>? _windowsSetup;

/// WebView2 needs a real https page for YouTube to accept the embed, so
/// the player page is written to a folder that WebView2 serves as
/// `https://<playerHost>/`.
Future<String> _setUpWindows() => _windowsSetup ??= () async {
  await ensureWebView2Environment();
  final support = await getApplicationSupportDirectory();
  final dir = Directory(p.join(support.path, 'youtube_player'));
  await dir.create(recursive: true);
  await File(p.join(dir.path, 'player.html'))
      .writeAsString(youtubePlayerHtml());
  return dir.path;
}();

class _WindowsPlayer extends StatefulWidget {
  final Uri src;
  final ValueChanged<YoutubePlayerHandle>? onCreated;

  const _WindowsPlayer({required this.src, this.onCreated});

  @override
  State<_WindowsPlayer> createState() => _WindowsPlayerState();
}

class _WindowsPlayerState extends State<_WindowsPlayer>
    implements YoutubePlayerHandle {
  final _ctl = win.WebviewController();
  final _activity = MediaActivityToken(ActiveMediaKind.youtube)..active = true;
  bool _ready = false;
  bool _failed = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _start();
    widget.onCreated?.call(this);
  }

  Future<void> _start() async {
    try {
      final folder = await _setUpWindows();
      if (_disposed) return;
      await _ctl.initialize();
      if (_disposed) return;
      await _ctl.setBackgroundColor(Colors.black);
      await blockMotionWindows(_ctl);
      await _ctl.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.deny);
      await _ctl.setDefaultContextMenusEnabled(false);
      await _ctl.addVirtualHostNameMapping(
        playerHost,
        folder,
        win.WebviewHostResourceAccessKind.allow,
      );
      await _ctl.loadUrl(
        Uri.https(playerHost, '/player.html', {
          'src': widget.src.toString(),
        }).toString(),
      );
      if (!_disposed && mounted) setState(() => _ready = true);
    } catch (_) {
      if (!_disposed && mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ctl.dispose();
    _activity.dispose();
    super.dispose();
  }

  @override
  Future<Duration?> position() async {
    if (!_ready) return null;
    try {
      final s = _seconds(await _ctl.executeScript('dcTime()'));
      return s == null ? null : Duration(milliseconds: (s * 1000).round());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> isPlaying() async {
    if (!_ready) return false;
    try {
      return _isTrue(await _ctl.executeScript('dcPlaying()'));
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Text(
            "Couldn't start the player",
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    if (!_ready) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: SizedBox.square(
            dimension: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Colors.white70,
            ),
          ),
        ),
      );
    }
    return win.Webview(_ctl, permissionRequested: denySensors);
  }
}
