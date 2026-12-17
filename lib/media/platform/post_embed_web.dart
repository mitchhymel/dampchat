import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../post_embeds.dart';

Future<bool> postEmbedSupported() async => true;

/// [post]'s embed page in an iframe. The embed page tells its parent how
/// tall it is (X: `twttr.private.resize`, Reddit: `resize.embed`), which
/// goes to [onHeight]. [autoplay] is for the native version: the app
/// can't reach into another site's iframe to start its videos.
class PostEmbedView extends StatefulWidget {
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
  State<PostEmbedView> createState() => _PostEmbedViewState();
}

class _PostEmbedViewState extends State<PostEmbedView> {
  static final _registered = <String>{};

  web.HTMLIFrameElement? _frame;
  late final JSFunction _listener = _onMessage.toJS;

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('message', _listener);
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _listener);
    super.dispose();
  }

  void _onMessage(web.MessageEvent e) {
    final frame = _frame;
    if (frame == null) return;
    final source = e.source as JSAny?;
    if (source == null || !source.strictEquals(frame.contentWindow).toDart) {
      return;
    }
    final h = embedHeightFromMessage(e.data.dartify());
    if (h != null && mounted) widget.onHeight(h);
  }

  @override
  Widget build(BuildContext context) {
    final src = widget.post.embedUri(dark: widget.dark);
    final viewType = 'dampchat-post:$src';
    if (_registered.add(viewType)) {
      ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
        final frame = web.HTMLIFrameElement()
          ..src = src.toString()
          ..allowFullscreen = true
          ..referrerPolicy = 'strict-origin-when-cross-origin';
        frame.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%'
          ..colorScheme = 'normal';
        return frame;
      });
    }
    return HtmlElementView(
      viewType: viewType,
      onPlatformViewCreated: (id) {
        final el = ui_web.platformViewRegistry.getViewById(id) as JSObject;
        if (el.isA<web.HTMLIFrameElement>()) {
          _frame = el as web.HTMLIFrameElement;
        }
      },
    );
  }
}

/// A site's embed page [src] in an iframe that fills its parent, sized by
/// the parent (players with a fixed size, like Spotify's). [onLoaded] runs
/// once the page has loaded. [prefix], [measure], [onHeight], [onFailed],
/// [onNavigate] and [onUrl] are for the native version; an iframe can't tell whether
/// the page failed, and links in it open new tabs anyway.
class WebEmbedView extends StatelessWidget {
  final Uri src;
  final String prefix;
  final bool measure;
  final bool autoplay;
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
    this.autoplay = false,
    this.onHeight,
    this.onLoaded,
    this.onNavigate,
    this.onUrl,
    super.key,
  });

  static final _registered = <String>{};

  @override
  Widget build(BuildContext context) {
    final viewType = 'dampchat-embed:$src';
    if (_registered.add(viewType)) {
      ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
        final frame = web.HTMLIFrameElement()
          ..src = src.toString()
          ..allow =
              'autoplay; clipboard-write; encrypted-media; fullscreen; '
              'picture-in-picture'
          ..referrerPolicy = 'strict-origin-when-cross-origin';
        frame.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%';
        return frame;
      });
    }
    return HtmlElementView(
      viewType: viewType,
      onPlatformViewCreated: (id) {
        final el = ui_web.platformViewRegistry.getViewById(id) as JSObject;
        if (el.isA<web.HTMLIFrameElement>()) {
          (el as web.HTMLIFrameElement).addEventListener(
            'load',
            ((web.Event _) => onLoaded?.call()).toJS,
          );
        }
      },
    );
  }
}

/// The browser's own cookies aren't the app's to clear.
Future<void> clearWebViewCookies() async {}
