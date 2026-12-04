import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/links.dart';
import '../settings/media_settings.dart';
import '../theme/dampchat_theme.dart';
import 'gif_links.dart';
import 'gif_player.dart';
import 'message_media.dart';

/// A GIF that a message links to, shown under the message. Tap plays or
/// pauses; the corner button opens the link. If the GIF can't be loaded
/// it shows [fallback] (the link itself when the message is only the
/// link), or nothing.
class LinkedGif extends StatefulWidget {
  final Client client;
  final String link;
  final Widget? fallback;

  const LinkedGif({
    required this.client,
    required this.link,
    this.fallback,
    super.key,
  });

  @override
  State<LinkedGif> createState() => _LinkedGifState();
}

class _LinkedGifState extends State<LinkedGif> {
  late Future<Uint8List> _bytes;
  bool _undecodable = false;

  /// The GIF's size once decoded; remembered per link so scrolling back
  /// doesn't jump.
  static final _sizes = <String, Size>{};

  @override
  void initState() {
    super.initState();
    _bytes = GifLinkCache.load(widget.link);
  }

  @override
  void didUpdateWidget(LinkedGif old) {
    super.didUpdateWidget(old);
    if (old.link != widget.link) {
      _bytes = GifLinkCache.load(widget.link);
      _undecodable = false;
    }
  }

  Widget _fallback() => widget.fallback ?? const SizedBox.shrink();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) {
        if (snap.hasError || _undecodable) return _fallback();
        final known = _sizes[widget.link];
        final size = previewSize(
          known == null ? null : known.width / known.height,
          maxW: 300,
          maxH: 260,
        );
        final bytes = snap.data;
        final Widget child;
        if (bytes == null) {
          child = Center(
            child: SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.muted),
            ),
          );
        } else {
          child = ValueListenableBuilder<MediaPrefs>(
            valueListenable: MediaPrefs.listenable(widget.client),
            builder: (context, prefs, _) => Stack(
              fit: StackFit.expand,
              children: [
                GifPlayer(
                  bytes: bytes,
                  autoplay: prefs.autoplayGifs,
                  onSize: (s) {
                    if (_sizes[widget.link] == s || s.height <= 0) return;
                    setState(() => _sizes[widget.link] = s);
                  },
                  errorBuilder: (_) {
                    // Not an image after all: show the link instead.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _undecodable = true);
                    });
                    return const SizedBox.shrink();
                  },
                ),
                const Positioned(left: 6, bottom: 6, child: MediaBadge('GIF')),
                Positioned(
                  right: 4,
                  top: 4,
                  child: GifCornerButton(
                    tooltip: 'Open link',
                    icon: Icons.open_in_new_rounded,
                    onPressed: () => openLink(context, widget.link),
                  ),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: PreviewFrame(
            size: size,
            semanticLabel: 'GIF from ${widget.link}',
            child: child,
          ),
        );
      },
    );
  }
}
