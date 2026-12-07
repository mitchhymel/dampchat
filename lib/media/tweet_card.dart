import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../formatting/links.dart';
import '../theme/dampchat_theme.dart';
import 'audio_focus.dart';
import 'tweet_links.dart';

const _cardWidth = 440.0;
const _xBlue = Color(0xFF1D9BF0);

/// A card under a message for an X (Twitter) post, laid out like the post
/// on X: avatar, name and handle, text, photos / video / GIFs, poll, the
/// post it quotes, date and counts. Tapping it opens the post. Videos play
/// right in the card. While loading it shows nothing; if the post can't be
/// loaded, [fallback] shows instead (a website preview card, or nothing).
class TweetCard extends StatefulWidget {
  final TweetLink link;

  /// Play GIFs on their own (Settings › Media › Autoplay GIFs).
  final bool autoplayGifs;
  final Widget? fallback;

  const TweetCard({
    required this.link,
    this.autoplayGifs = true,
    this.fallback,
    super.key,
  });

  @override
  State<TweetCard> createState() => _TweetCardState();
}

class _TweetCardState extends State<TweetCard> {
  late Future<Tweet?> _tweet = TweetCache.load(widget.link);

  @override
  void didUpdateWidget(TweetCard old) {
    super.didUpdateWidget(old);
    if (old.link != widget.link) _tweet = TweetCache.load(widget.link);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Tweet?>(
      future: _tweet,
      builder: (context, snap) {
        final t = snap.data;
        if (t == null) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox.shrink();
          }
          return widget.fallback ?? const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _cardWidth),
            child: TweetView(tweet: t, autoplayGifs: widget.autoplayGifs),
          ),
        );
      },
    );
  }
}

/// The post itself, without loading. Public so tests and screenshots can
/// show one from fixed data.
class TweetView extends StatelessWidget {
  final Tweet tweet;
  final bool autoplayGifs;

  /// A quoted post: smaller, no counts, inside its quoting post.
  final bool quoted;

  const TweetView({
    required this.tweet,
    this.autoplayGifs = true,
    this.quoted = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final t = tweet;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Header(tweet: t, compact: quoted),
        if (t.replyingTo case final to?) ...[
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              text: 'Replying to ',
              children: [
                TextSpan(
                  text: '@$to',
                  style: const TextStyle(color: _xBlue),
                ),
              ],
            ),
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ],
        if (t.text.isNotEmpty) ...[
          SizedBox(height: quoted ? 4 : 8),
          Text.rich(
            _postText(t.text),
            maxLines: quoted ? 6 : 20,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.text,
              fontSize: quoted ? 14 : 15,
              height: 1.35,
            ),
          ),
        ],
        if (t.poll case final poll?) ...[
          const SizedBox(height: 10),
          _PollView(poll: poll),
        ],
        if (t.media.isNotEmpty) ...[
          SizedBox(height: quoted ? 8 : 10),
          _MediaGrid(
            media: t.media,
            sensitive: t.sensitive,
            autoplayGifs: autoplayGifs,
          ),
        ],
        if (t.quote case final q?) ...[
          const SizedBox(height: 10),
          TweetView(tweet: q, autoplayGifs: autoplayGifs, quoted: true),
        ],
        if (!quoted) ...[
          if (t.createdAt case final at?) ...[
            const SizedBox(height: 10),
            Text(
              _dateLabel(context, at.toLocal(), t.views),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
          if (t.replies != null || t.reposts != null || t.likes != null) ...[
            const SizedBox(height: 6),
            Divider(height: 1, color: c.divider),
            const SizedBox(height: 6),
            _Stats(tweet: t),
          ],
        ],
      ],
    );
    return Semantics(
      container: true,
      link: true,
      label:
          '${quoted ? 'Quoted post' : 'Post on X'} by ${t.authorName} '
          '@${t.authorHandle}: ${t.text}',
      child: Material(
        color: quoted ? Colors.transparent : c.input,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(quoted ? 12 : 14),
          side: BorderSide(color: c.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openLink(context, t.url.toString()),
          child: Padding(
            padding: EdgeInsets.all(quoted ? 10 : 12),
            child: body,
          ),
        ),
      ),
    );
  }

  /// URLs, @mentions and #hashtags in X blue, like on X.
  static TextSpan _postText(String text) {
    final pattern = RegExp(
      r'''(?:https?://[^\s<>"]+)|(?:(?<![\w@])@\w{1,15})|(?:(?<![\w#&])#\w+)''',
    );
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      var s = m.group(0)!;
      // Show links without their scheme, as X does.
      if (s.startsWith('http')) s = s.replaceFirst(RegExp(r'^https?://'), '');
      spans.add(
        TextSpan(
          text: s,
          style: const TextStyle(color: _xBlue),
        ),
      );
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(children: spans);
  }

  static String _dateLabel(BuildContext context, DateTime at, int? views) {
    final l = MaterialLocalizations.of(context);
    final time = l.formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat:
          MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false,
    );
    final parts = [time, '${l.formatShortMonthDay(at)}, ${at.year}'];
    if (views != null && views > 0) parts.add('${compactCount(views)} Views');
    return parts.join(' · ');
  }
}

/// 999, 1.2K, 34K, 1.2M, like X shows counts.
String compactCount(int n) {
  String trim(double v) {
    final s = v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  if (n < 1000) return '$n';
  if (n < 1000000) return '${trim(n / 1000)}K';
  if (n < 1000000000) return '${trim(n / 1000000)}M';
  return '${trim(n / 1000000000)}B';
}

class _Header extends StatelessWidget {
  final Tweet tweet;
  final bool compact;

  const _Header({required this.tweet, required this.compact});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final size = compact ? 22.0 : 40.0;
    final name = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            tweet.authorName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.w700,
              fontSize: compact ? 14 : 15,
            ),
          ),
        ),
        if (tweet.verified) ...[
          const SizedBox(width: 3),
          Icon(Icons.verified, size: compact ? 15 : 17, color: _xBlue),
        ],
      ],
    );
    final handle = Text(
      '@${tweet.authorHandle}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: c.muted, fontSize: compact ? 13 : 14),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ClipOval(
          child: Container(
            width: size,
            height: size,
            color: c.selected,
            child: tweet.avatarUrl == null
                ? null
                : Image.network(
                    tweet.avatarUrl!,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
          ),
        ),
        SizedBox(width: compact ? 6 : 10),
        Expanded(
          child: compact
              ? Row(
                  children: [
                    Flexible(child: name),
                    const SizedBox(width: 4),
                    Flexible(child: handle),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [name, handle],
                ),
        ),
        if (!compact)
          Semantics(
            excludeSemantics: true,
            child: CustomPaint(
              size: const Size.square(18),
              painter: _XLogoPainter(c.text),
            ),
          ),
      ],
    );
  }
}

/// X's logo: a thick stroke from top left to bottom right, crossed by a
/// thin one. Drawn rather than typed, since few fonts have 𝕏.
class _XLogoPainter extends CustomPainter {
  final Color color;

  const _XLogoPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..color = color;
    final thick = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.32, 0)
      ..lineTo(w, h)
      ..lineTo(w * 0.68, h)
      ..close();
    canvas.drawPath(thick, fill);
    final thin = Paint()
      ..color = color
      ..strokeWidth = w * 0.09
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(Offset(w * 0.93, 0), Offset(w * 0.07, h), thin);
  }

  @override
  bool shouldRepaint(_XLogoPainter old) => old.color != color;
}

class _Stats extends StatelessWidget {
  final Tweet tweet;

  const _Stats({required this.tweet});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    Widget stat(IconData icon, int? n, String label) => Expanded(
      child: Semantics(
        label: n == null ? null : '$n $label',
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(icon, size: 17, color: c.muted),
            const SizedBox(width: 5),
            if (n != null)
              Text(
                compactCount(n),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        stat(Icons.chat_bubble_outline, tweet.replies, 'replies'),
        stat(Icons.repeat, tweet.reposts, 'reposts'),
        stat(Icons.favorite_border, tweet.likes, 'likes'),
      ],
    );
  }
}

class _PollView extends StatelessWidget {
  final TweetPoll poll;

  const _PollView({required this.poll});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final top = poll.choices
        .map((ch) => ch.percentage)
        .fold<double>(0, (a, b) => b > a ? b : a);
    final ended = poll.endsAt == null || poll.endsAt!.isBefore(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final ch in poll.choices)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: (ch.percentage / 100).clamp(0.0, 1.0),
                      child: ColoredBox(
                        color: ch.percentage == top && top > 0
                            ? _xBlue.withValues(alpha: 0.45)
                            : c.selected,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            ch.label,
                            style: TextStyle(
                              color: c.text,
                              fontWeight: ch.percentage == top && top > 0
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        Text(
                          '${ch.percentage.round()}%',
                          style: TextStyle(color: c.text),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        Text(
          '${compactCount(poll.totalVotes)} votes · '
          '${ended ? 'Final results' : 'Poll open'}',
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
      ],
    );
  }
}

/// Up to four photos / videos, laid out like X: one fills the width, two
/// side by side, three as one tall and two stacked, four in a grid.
class _MediaGrid extends StatefulWidget {
  final List<TweetMedia> media;
  final bool sensitive;
  final bool autoplayGifs;

  const _MediaGrid({
    required this.media,
    required this.sensitive,
    required this.autoplayGifs,
  });

  @override
  State<_MediaGrid> createState() => _MediaGridState();
}

class _MediaGridState extends State<_MediaGrid> {
  late bool _hidden = widget.sensitive;

  @override
  Widget build(BuildContext context) {
    final media = widget.media.take(4).toList();
    Widget tile(int i) => _MediaTile(
      media: media[i],
      autoplayGifs: widget.autoplayGifs,
      onOpenPhoto: () => _openPhotos(context, media, i),
    );
    const gap = 2.0;
    Widget grid;
    switch (media.length) {
      case 1:
        final aspect = (media.first.aspectRatio ?? 16 / 9).clamp(0.75, 2.2);
        grid = AspectRatio(aspectRatio: aspect, child: tile(0));
      case 2:
        grid = AspectRatio(
          aspectRatio: 16 / 9,
          child: Row(
            children: [
              Expanded(child: tile(0)),
              const SizedBox(width: gap),
              Expanded(child: tile(1)),
            ],
          ),
        );
      case 3:
        grid = AspectRatio(
          aspectRatio: 16 / 9,
          child: Row(
            children: [
              Expanded(child: tile(0)),
              const SizedBox(width: gap),
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: tile(1)),
                    const SizedBox(height: gap),
                    Expanded(child: tile(2)),
                  ],
                ),
              ),
            ],
          ),
        );
      default:
        grid = AspectRatio(
          aspectRatio: 16 / 9,
          child: Column(
            children: [
              for (final row in [0, 2]) ...[
                if (row > 0) const SizedBox(height: gap),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(child: tile(row)),
                      const SizedBox(width: gap),
                      Expanded(child: tile(row + 1)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: _hidden
          ? Stack(
              children: [
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                  child: IgnorePointer(child: grid),
                ),
                Positioned.fill(
                  child: Material(
                    color: Colors.black38,
                    child: InkWell(
                      onTap: () => setState(() => _hidden = false),
                      child: const Center(
                        child: Text(
                          'Sensitive content. Tap to show.',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : grid,
    );
  }

  void _openPhotos(BuildContext context, List<TweetMedia> media, int index) {
    final photos = media.where((m) => m.type == TweetMediaType.photo).toList();
    final start = photos.indexOf(media[index]);
    if (start < 0) return;
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, _, _) => _PhotoViewer(photos: photos, initial: start),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }
}

class _MediaTile extends StatelessWidget {
  final TweetMedia media;
  final bool autoplayGifs;
  final VoidCallback onOpenPhoto;

  const _MediaTile({
    required this.media,
    required this.autoplayGifs,
    required this.onOpenPhoto,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final image = Image.network(
      media.imageUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => ColoredBox(color: c.selected),
    );
    if (media.type == TweetMediaType.photo || media.videoUrl == null) {
      return Semantics(
        image: true,
        label: 'Photo',
        child: GestureDetector(
          onTap: onOpenPhoto,
          child: MouseRegion(
            cursor: SystemMouseCursors.zoomIn,
            child: ColoredBox(color: c.selected, child: image),
          ),
        ),
      );
    }
    return _InlineVideo(
      media: media,
      poster: image,
      autoplay: media.type == TweetMediaType.gif && autoplayGifs,
    );
  }
}

/// A post's video or GIF: the poster frame with a play button, then the
/// video itself, right in the card. GIFs (X stores them as silent mp4s)
/// loop silently, and start on their own when GIFs autoplay. Tapping a
/// playing video pauses it. If the video can't be played here, play opens
/// the post instead.
class _InlineVideo extends StatefulWidget {
  final TweetMedia media;
  final Widget poster;
  final bool autoplay;

  const _InlineVideo({
    required this.media,
    required this.poster,
    required this.autoplay,
  });

  @override
  State<_InlineVideo> createState() => _InlineVideoState();
}

class _InlineVideoState extends State<_InlineVideo> {
  VideoPlayerController? _controller;
  bool _starting = false;
  bool _failed = false;

  bool get _isGif => widget.media.type == TweetMediaType.gif;

  @override
  void initState() {
    super.initState();
    if (widget.autoplay) _start();
  }

  @override
  void dispose() {
    AudioFocus.release(this);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting || _controller != null) return;
    setState(() => _starting = true);
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.media.videoUrl!),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: _isGif),
    );
    try {
      await controller.initialize();
      await controller.setLooping(_isGif);
      if (_isGif) await controller.setVolume(0);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      controller.addListener(_onTick);
      setState(() {
        _controller = controller;
        _starting = false;
      });
      _play();
    } catch (_) {
      await controller.dispose();
      if (mounted) {
        setState(() {
          _starting = false;
          _failed = true;
        });
      }
    }
  }

  void _onTick() {
    final c = _controller;
    if (c == null || !mounted) return;
    final v = c.value;
    if (!v.isLooping && !v.isPlaying && v.position >= v.duration) {
      AudioFocus.release(this);
    }
    setState(() {});
  }

  void _play() {
    final c = _controller;
    if (c == null) return;
    if (!_isGif) AudioFocus.claim(this, () => _controller?.pause());
    final v = c.value;
    if (!v.isLooping && v.position >= v.duration) c.seekTo(Duration.zero);
    c.play();
  }

  void _toggle() {
    final c = _controller;
    if (c == null) {
      if (_failed) {
        // Can't play here (e.g. Linux, which has no video player).
        final url = widget.media.videoUrl;
        if (url != null) openLink(context, url);
        return;
      }
      _start();
      return;
    }
    if (c.value.isPlaying) {
      c.pause();
      AudioFocus.release(this);
    } else {
      _play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final playing = c?.value.isPlaying ?? false;
    return Semantics(
      button: true,
      label: _isGif ? 'GIF' : 'Video',
      child: GestureDetector(
        onTap: _toggle,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Colors.black, child: widget.poster),
            if (c != null && c.value.isInitialized)
              ColoredBox(
                color: Colors.black,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: c.value.aspectRatio,
                    child: VideoPlayer(c),
                  ),
                ),
              ),
            if (!playing)
              Center(
                child: _starting
                    ? const SizedBox.square(
                        dimension: 36,
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    : Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: _xBlue,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: Icon(
                          _failed ? Icons.open_in_new : Icons.play_arrow,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
              ),
            if (_isGif)
              Positioned(left: 8, bottom: 8, child: _Badge(text: 'GIF'))
            else if (c != null && c.value.isInitialized)
              Positioned(
                left: 8,
                bottom: 8,
                child: _Badge(
                  text: _clock(
                    playing
                        ? c.value.duration - c.value.position
                        : c.value.duration,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _clock(Duration d) {
    if (d.isNegative) d = Duration.zero;
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _Badge extends StatelessWidget {
  final String text;

  const _Badge({required this.text});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// A post's photos filling the window: swipe or arrow keys between them,
/// pinch or scroll to zoom, Esc or tap outside to close.
class _PhotoViewer extends StatefulWidget {
  final List<TweetMedia> photos;
  final int initial;

  const _PhotoViewer({required this.photos, required this.initial});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final next = (_index + delta).clamp(0, widget.photos.length - 1);
    _pages.animateToPage(
      next,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.photos.length > 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: widget.photos.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Center(
                      child: Image.network(
                        // name=orig is the full-size upload.
                        widget.photos[i].imageUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white54,
                          size: 48,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    tooltip: 'Close',
                    color: Colors.white,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
              if (many)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        '${_index + 1} / ${widget.photos.length}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  ),
                ),
              if (many && _index > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: 'Previous',
                    color: Colors.white,
                    icon: const Icon(Icons.chevron_left, size: 36),
                    onPressed: () => _go(-1),
                  ),
                ),
              if (many && _index < widget.photos.length - 1)
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: 'Next',
                    color: Colors.white,
                    icon: const Icon(Icons.chevron_right, size: 36),
                    onPressed: () => _go(1),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
