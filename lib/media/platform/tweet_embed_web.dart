import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../tweet_embed_html.dart';

Future<bool> tweetEmbedSupported() async => true;

/// X's embedded post for [id] in an iframe. The embed page tells its parent
/// how tall it is (`twttr.private.resize`), the same message X's
/// widgets.js listens for, which goes to [onHeight].
class TweetEmbedView extends StatefulWidget {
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
  State<TweetEmbedView> createState() => _TweetEmbedViewState();
}

class _TweetEmbedViewState extends State<TweetEmbedView> {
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
    final h = tweetEmbedHeightFromMessage(e.data.dartify());
    if (h != null && mounted) widget.onHeight(h);
  }

  @override
  Widget build(BuildContext context) {
    final src = tweetEmbedUri(widget.id, dark: widget.dark);
    final viewType = 'dampchat-tweet:$src';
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
