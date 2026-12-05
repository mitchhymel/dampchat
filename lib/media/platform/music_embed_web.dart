import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

/// The service's embeddable player (Spotify, Apple Music, YouTube) in an
/// iframe.
class MusicEmbed extends StatelessWidget {
  final Uri uri;
  final double height;

  const MusicEmbed({required this.uri, required this.height, super.key});

  static final _registered = <String>{};

  @override
  Widget build(BuildContext context) {
    final viewType = 'dampchat-music-embed:$uri';
    if (_registered.add(viewType)) {
      ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
        final frame = web.HTMLIFrameElement()
          ..src = uri.toString()
          ..allow =
              'autoplay; clipboard-write; encrypted-media; fullscreen; '
              'picture-in-picture'
          ..referrerPolicy = 'strict-origin-when-cross-origin'
          ..loading = 'lazy';
        frame.style
          ..border = '0'
          ..borderRadius = '12px'
          ..width = '100%'
          ..height = '100%';
        return frame;
      });
    }
    return SizedBox(
      height: height,
      child: HtmlElementView(viewType: viewType),
    );
  }
}
