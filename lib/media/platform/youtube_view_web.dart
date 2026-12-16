import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../youtube_links.dart';
import 'youtube_view_api.dart';

Future<YoutubeInlineSupport> youtubeInlineSupport() async =>
    YoutubeInlineSupport.iframe;

/// The YouTube player in an iframe. Fills its parent.
class YoutubeView extends StatelessWidget {
  final YoutubeLink link;
  final Duration start;
  final bool autoplay;
  final ValueChanged<YoutubePlayerHandle>? onCreated;

  /// Not used on web: YouTube's own message in the iframe, with its
  /// "Watch on YouTube" link, works in a browser.
  final ValueChanged<int>? onError;

  const YoutubeView({
    required this.link,
    this.start = Duration.zero,
    this.autoplay = true,
    this.onCreated,
    this.onError,
    super.key,
  });

  static final _registered = <String>{};

  @override
  Widget build(BuildContext context) {
    final src = link.embedUri(
      start: start,
      autoplay: autoplay,
      fullscreenButton: true,
    );
    final viewType = 'dampchat-youtube:$src';
    if (_registered.add(viewType)) {
      ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
        final frame = web.HTMLIFrameElement()
          ..src = src.toString()
          ..allow = 'autoplay; encrypted-media; fullscreen; picture-in-picture'
          ..allowFullscreen = true
          ..referrerPolicy = 'strict-origin-when-cross-origin';
        frame.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%';
        return frame;
      });
    }
    return HtmlElementView(viewType: viewType);
  }
}
