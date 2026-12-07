import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';
import 'platform/tweet_embed.dart';
import 'tweet_card.dart';
import 'tweet_links.dart';

const _embedWidth = 440.0;
const _loadingHeight = 180.0;

/// A card under a message for an X post, using X's own embed (the same
/// post box sites get from X's "Embed post"), in a webview. Grows to the
/// post's height once it has loaded. Where there's no webview (Linux,
/// Windows without WebView2), or the embed fails or never reports its
/// size, it shows the app's own [TweetCard] instead.
class TweetEmbedCard extends StatefulWidget {
  final TweetLink link;
  final bool autoplayGifs;
  final Widget? fallback;

  const TweetEmbedCard({
    required this.link,
    this.autoplayGifs = true,
    this.fallback,
    super.key,
  });

  @override
  State<TweetEmbedCard> createState() => _TweetEmbedCardState();
}

class _TweetEmbedCardState extends State<TweetEmbedCard> {
  bool? _supported;
  bool _failed = false;
  double? _height;

  @override
  void initState() {
    super.initState();
    tweetEmbedSupported().then((s) {
      if (mounted) setState(() => _supported = s);
    });
    // X's script reports a size within a second or two; if it never does
    // (blocked, offline), fall back to the app's own card.
    Future.delayed(const Duration(seconds: 15), () {
      if (mounted && _height == null) setState(() => _failed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final supported = _supported;
    if (supported == null) return const SizedBox.shrink();
    if (!supported || _failed) {
      return TweetCard(
        link: widget.link,
        autoplayGifs: widget.autoplayGifs,
        fallback: widget.fallback,
      );
    }
    final c = DampColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final h = _height;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _embedWidth),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 150),
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: h ?? _loadingHeight,
            child: Stack(
              children: [
                // Kept hidden while loading: WebView2 paints white first.
                Positioned.fill(
                  child: Opacity(
                    opacity: h == null ? 0 : 1,
                    child: TweetEmbedView(
                      id: widget.link.id,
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
    );
  }
}
