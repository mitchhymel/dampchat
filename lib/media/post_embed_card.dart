import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';
import 'platform/post_embed.dart';
import 'post_embeds.dart';

const _embedWidth = 440.0;
const _loadingHeight = 180.0;

/// A card under a message for an X or Reddit post: the site's own embed
/// (the same post box it gives other websites), in a webview, grown to the
/// post's height once it has loaded. Where there's no webview (Linux,
/// Windows without WebView2), or the embed fails or never reports its size,
/// [fallback] shows instead (the website preview card, or nothing).
class PostEmbedCard extends StatefulWidget {
  final PostEmbed post;
  final Widget? fallback;

  const PostEmbedCard({required this.post, this.fallback, super.key});

  @override
  State<PostEmbedCard> createState() => _PostEmbedCardState();
}

class _PostEmbedCardState extends State<PostEmbedCard> {
  bool? _supported;
  bool _failed = false;
  double? _height;

  @override
  void initState() {
    super.initState();
    postEmbedSupported().then((s) {
      if (mounted) setState(() => _supported = s);
    });
    // Embeds report a size within a second or two; if one never does
    // (blocked, offline, deleted), show the fallback instead.
    Future.delayed(const Duration(seconds: 15), () {
      if (mounted && _height == null) setState(() => _failed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final supported = _supported;
    if (supported == null) return const SizedBox.shrink();
    if (!supported || _failed) {
      return widget.fallback ?? const SizedBox.shrink();
    }
    final c = DampColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final h = _height;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _embedWidth),
        child: Semantics(
          container: true,
          label: '${widget.post.siteName} post',
          child: AnimatedSize(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: h ?? _loadingHeight,
              child: Stack(
                children: [
                  // Hidden while loading: webviews paint white first.
                  Positioned.fill(
                    child: Opacity(
                      opacity: h == null ? 0 : 1,
                      child: PostEmbedView(
                        post: widget.post,
                        dark: dark,
                        onHeight: (v) {
                          if (v != _height) setState(() => _height = v);
                        },
                        onFailed: () {
                          if (mounted && _height == null) {
                            setState(() => _failed = true);
                          }
                        },
                      ),
                    ),
                  ),
                  if (h == null)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: c.input,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: c.divider),
                        ),
                        alignment: Alignment.center,
                        child: SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: c.muted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
