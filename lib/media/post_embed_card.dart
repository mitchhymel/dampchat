import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import 'platform/post_embed.dart';
import 'post_embeds.dart';
import 'reddit_share.dart';

const _embedWidth = 440.0;
const _loadingHeight = 180.0;

/// A card under a message for an X or Reddit post: the site's own embed
/// (the same post box it gives other websites), in a webview, grown to the
/// post's height once it has loaded. Where there's no webview (Linux,
/// Windows without WebView2), or the embed fails or never reports its size,
/// [fallback] shows instead (the website preview card, or nothing). With
/// [autoplay], videos in the post start by themselves, muted.
class PostEmbedCard extends StatefulWidget {
  final PostEmbed post;
  final Widget? fallback;
  final bool autoplay;

  const PostEmbedCard({
    required this.post,
    this.fallback,
    this.autoplay = false,
    super.key,
  });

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
                        // Reloads the page when autoplay is switched.
                        key: ValueKey(widget.autoplay),
                        post: widget.post,
                        dark: dark,
                        autoplay: widget.autoplay,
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

/// A card under a message for a Reddit share link (`reddit.com/r/<sub>/s/
/// <code>`): once [RedditShareResolver] has found which post it points at,
/// that post's [PostEmbedCard]. If it can't be found, [fallback] (the
/// website preview card, or nothing).
class RedditShareCard extends StatefulWidget {
  final Client client;
  final String url;
  final Widget? fallback;
  final bool autoplay;

  const RedditShareCard({
    required this.client,
    required this.url,
    this.fallback,
    this.autoplay = false,
    super.key,
  });

  @override
  State<RedditShareCard> createState() => _RedditShareCardState();
}

class _RedditShareCardState extends State<RedditShareCard> {
  PostEmbed? _post;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _post = RedditShareResolver.known(widget.url);
    if (_post != null) {
      _done = true;
      return;
    }
    RedditShareResolver.resolve(widget.client, widget.url).then((p) {
      if (mounted) {
        setState(() {
          _post = p;
          _done = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_done) return const SizedBox.shrink();
    final post = _post;
    if (post == null) return widget.fallback ?? const SizedBox.shrink();
    return PostEmbedCard(
      key: ValueKey('post ${post.site.name} ${post.id}'),
      post: post,
      fallback: widget.fallback,
      autoplay: widget.autoplay,
    );
  }
}
