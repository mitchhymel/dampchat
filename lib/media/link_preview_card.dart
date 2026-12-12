import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../desktop/background_pause.dart';
import '../formatting/links.dart';
import '../theme/dampchat_theme.dart';
import 'link_previews.dart';
import '../widgets/hover_ink.dart';

const _cardWidth = 400.0;
const _thumbSize = 64.0;

/// A card under a message for a website link: the site's name, the page's
/// title and description, and its picture, as the user's homeserver
/// fetched them. Tapping it opens the link. Shows nothing while loading or
/// if the page has no preview, so the message just keeps its link.
class LinkPreviewCard extends StatefulWidget {
  final Client client;
  final Uri url;

  const LinkPreviewCard({required this.client, required this.url, super.key});

  @override
  State<LinkPreviewCard> createState() => _LinkPreviewCardState();
}

class _LinkPreviewCardState extends State<LinkPreviewCard> {
  late Future<LinkPreview?> _preview;

  @override
  void initState() {
    super.initState();
    _preview = LinkPreviewCache.load(widget.client, widget.url);
  }

  @override
  void didUpdateWidget(LinkPreviewCard old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.client != widget.client) {
      _preview = LinkPreviewCache.load(widget.client, widget.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LinkPreview?>(
      future: _preview,
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _cardWidth),
            child: _Card(client: widget.client, preview: p),
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final Client client;
  final LinkPreview preview;

  const _Card({required this.client, required this.preview});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final p = preview;
    final image = p.image;
    final large = p.largeImage;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          p.siteLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
        if (p.title case final title?) ...[
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.accent,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (p.description case final description?) ...[
          const SizedBox(height: 2),
          Text(
            description,
            maxLines: large ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.text, fontSize: 13),
          ),
        ],
      ],
    );
    return Semantics(
      container: true,
      link: true,
      label:
          'Link preview: ${p.siteLabel}'
          '${p.title == null ? '' : ', ${p.title}'}',
      child: Material(
        color: c.input,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: () => openLink(context, p.url.toString()),
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: c.accent, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: text),
                    if (image != null && !large) ...[
                      const SizedBox(width: 10),
                      _PreviewImage(
                        client: client,
                        mxc: image,
                        width: _thumbSize,
                        height: _thumbSize,
                      ),
                    ],
                  ],
                ),
                if (image != null && large) ...[
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final aspect = p.imageWidth! / p.imageHeight!;
                      // Keep the shape, but crop very wide banners so they
                      // stay tall enough to see.
                      final h = (w / aspect).clamp(w / 2.5, w / 1.3);
                      return _PreviewImage(
                        client: client,
                        mxc: image,
                        width: w,
                        height: h,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The page's picture, from the homeserver's copy (authenticated media).
/// Disappears if it can't be loaded.
class _PreviewImage extends StatefulWidget {
  final Client client;
  final Uri mxc;
  final double width;
  final double height;

  const _PreviewImage({
    required this.client,
    required this.mxc,
    required this.width,
    required this.height,
  });

  @override
  State<_PreviewImage> createState() => _PreviewImageState();
}

class _PreviewImageState extends State<_PreviewImage> {
  // Resolving the URL may check once whether the server has authenticated
  // media, so remember it per image.
  static final _urls = <String, Future<Uri>>{};

  late Future<Uri> _url;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(_PreviewImage old) {
    super.didUpdateWidget(old);
    if (old.mxc != widget.mxc) _resolve();
  }

  void _resolve() {
    // One size for both layouts, big enough for the large one on high-DPI
    // screens; the server scales it down, keeping its shape.
    _url = _urls.putIfAbsent(
      widget.mxc.toString(),
      () => widget.mxc.getThumbnailUri(
        widget.client,
        width: 800,
        height: 600,
        method: ThumbnailMethod.scale,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return FutureBuilder<Uri>(
      future: _url,
      builder: (context, snap) {
        final uri = snap.data;
        if (snap.hasError || (uri != null && uri.toString().isEmpty)) {
          return const SizedBox.shrink();
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: widget.width,
            height: widget.height,
            color: c.selected,
            child: uri == null
                ? null
                : PauseImageInBackground(
                    builder: (context, frameBuilder) => Image.network(
                      uri.toString(),
                      width: widget.width,
                      height: widget.height,
                      fit: BoxFit.cover,
                      headers: {
                        'authorization':
                            'Bearer ${widget.client.accessToken}',
                      },
                      frameBuilder: frameBuilder,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
          ),
        );
      },
    );
  }
}
