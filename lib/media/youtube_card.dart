import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../formatting/links.dart';
import '../theme/dampchat_theme.dart';
import 'platform/youtube_view.dart';
import 'youtube_links.dart';

const _cardWidth = 400.0;
const _shortWidth = 240.0;
const _youtubeRed = Color(0xFFFF0033);

/// A card under a message for a YouTube link: the video's thumbnail, title
/// and channel. Tapping play swaps the thumbnail for YouTube's player right
/// in the card; the expand button plays it filling the window. Where the
/// app can't host the player (Linux, Windows without WebView2), play opens
/// the video in the browser.
///
/// With [autoplay] (Settings > Media > Autoplay videos in link previews),
/// the card starts playing by itself, muted, when it appears and no other
/// card is playing. Once the user stops it, it waits for a tap again.
class YoutubeCard extends StatefulWidget {
  final YoutubeLink link;
  final bool autoplay;

  const YoutubeCard({required this.link, this.autoplay = false, super.key});

  @override
  State<YoutubeCard> createState() => _YoutubeCardState();
}

class _YoutubeCardState extends State<YoutubeCard> {
  /// The card playing now, anywhere in the app. Starting another stops it.
  static _YoutubeCardState? _active;

  Future<YoutubeInfo>? _info;
  YoutubeInlineSupport? _support;

  bool _playing = false;

  /// Playing because of autoplay, so with the sound off.
  bool _autoStarted = false;

  /// The user stopped this card: autoplay leaves it alone from then on.
  bool _stoppedByUser = false;

  /// Where to start next time: the link's own time, then wherever the
  /// video was when it last stopped.
  late Duration _resumeAt = widget.link.start;

  /// Bumped to rebuild the player from [_resumeAt].
  int _playerGeneration = 0;
  YoutubePlayerHandle? _handle;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(YoutubeCard old) {
    super.didUpdateWidget(old);
    if (old.link != widget.link) {
      _stop();
      _resumeAt = widget.link.start;
      _stoppedByUser = false;
      _load();
    } else if (old.autoplay != widget.autoplay) {
      if (widget.autoplay) {
        _autoStart();
      } else if (_autoStarted) {
        _stop();
      }
    }
  }

  void _load() {
    if (!kIsWeb) _info = YoutubeInfoCache.load(widget.link);
    youtubeInlineSupport().then((s) {
      if (!mounted) return;
      setState(() => _support = s);
      _autoStart();
    });
  }

  /// Starts playing muted when autoplay is on, the player can show in the
  /// card, and nothing else is playing.
  void _autoStart() {
    if (!widget.autoplay || _playing || _stoppedByUser) return;
    final support = _support;
    if (support == null || support == YoutubeInlineSupport.none) return;
    if (_active != null && !identical(_active, this)) return;
    _active = this;
    setState(() {
      _playing = true;
      _autoStarted = true;
      _playerGeneration++;
    });
  }

  @override
  void dispose() {
    if (identical(_active, this)) _active = null;
    super.dispose();
  }

  void _play() {
    if (_support == YoutubeInlineSupport.none) {
      openLink(context, widget.link.url);
      return;
    }
    final other = _active;
    if (other != null && !identical(other, this)) other._stop();
    _active = this;
    setState(() {
      _playing = true;
      _autoStarted = false;
      _playerGeneration++;
    });
  }

  /// The Stop button: also keeps autoplay from starting it again.
  void _stopPressed() {
    _stoppedByUser = true;
    _stop();
  }

  void _stop() {
    if (identical(_active, this)) _active = null;
    if (!mounted || !_playing) return;
    setState(() {
      _playing = false;
      _autoStarted = false;
      _handle = null;
    });
  }

  /// Stops the card's player (remembering where it was) and plays from the
  /// same spot filling the window. Back in the card, it carries on from
  /// where full window left off if it was still playing.
  Future<void> _expand() async {
    var at = _resumeAt;
    final handle = _handle;
    if (_playing && handle != null) at = await handle.position() ?? at;
    if (!mounted) return;
    _stop();
    final other = _active;
    if (other != null && !identical(other, this)) other._stop();
    final result = await Navigator.of(context).push(
      PageRouteBuilder<_FullWindowResult>(
        opaque: true,
        pageBuilder: (_, _, _) =>
            YoutubeFullWindowPage(link: widget.link, start: at),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
    if (!mounted) return;
    _resumeAt = result?.position ?? at;
    if (result?.playing ?? false) {
      _play();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final link = widget.link;
    final aspect = link.isShort ? 9 / 16 : 16 / 9;
    final canExpand = _support == YoutubeInlineSupport.webview;

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: link.isShort ? _shortWidth : _cardWidth,
        ),
        child: FutureBuilder<YoutubeInfo>(
          future: _info,
          builder: (context, snap) {
            final info = snap.data;
            final loading =
                _info != null && snap.connectionState != ConnectionState.done;
            final title = info?.title ?? (loading ? null : 'YouTube video');
            final subtitle = [
              if (info?.channel case final ch? when ch.isNotEmpty) ch,
              link.isShort ? 'YouTube Shorts' : 'YouTube',
            ].join(' · ');
            return Semantics(
              container: true,
              label:
                  'YouTube video${title == null ? '' : ': $title'}'
                  '${info?.channel == null ? '' : ', ${info!.channel}'}',
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: c.input,
                  borderRadius: BorderRadius.circular(12),
                  border: const Border(
                    left: BorderSide(color: _youtubeRed, width: 4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AspectRatio(
                      aspectRatio: aspect,
                      child: _playing
                          ? YoutubeView(
                              key: ValueKey(_playerGeneration),
                              link: link,
                              start: _resumeAt,
                              muted: _autoStarted,
                              onCreated: (h) => _handle = h,
                            )
                          : _Thumbnail(
                              uri: info?.thumbnail ?? link.thumbnailUri,
                              startAt: _resumeAt,
                              external: _support == YoutubeInlineSupport.none,
                              onPlay: _play,
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (title == null)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: c.muted,
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.text,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 12,
                                  ),
                                ),
                                if (_support == YoutubeInlineSupport.none)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      "Plays in your browser (this device "
                                      "can't play YouTube in the app)",
                                      style: TextStyle(
                                        color: c.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (_playing)
                            IconButton(
                              tooltip: 'Stop video',
                              visualDensity: VisualDensity.compact,
                              iconSize: 20,
                              color: c.muted,
                              onPressed: _stopPressed,
                              icon: const Icon(Icons.stop_rounded),
                            ),
                          if (canExpand)
                            IconButton(
                              tooltip: 'Play full window',
                              visualDensity: VisualDensity.compact,
                              iconSize: 20,
                              color: c.muted,
                              onPressed: _expand,
                              icon: const Icon(Icons.fullscreen_rounded),
                            ),
                          IconButton(
                            tooltip: 'Open in YouTube',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            color: c.muted,
                            onPressed: () => openLink(context, link.url),
                            icon: const Icon(Icons.open_in_new_rounded),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final Uri uri;
  final Duration startAt;
  final bool external;
  final VoidCallback onPlay;

  const _Thumbnail({
    required this.uri,
    required this.startAt,
    required this.external,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Semantics(
      button: true,
      label: external ? 'Play in browser' : 'Play video',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onPlay,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Colors.black,
                child: Image.network(
                  uri.toString(),
                  fit: BoxFit.cover,
                  // i.ytimg.com may not allow the web app to read the
                  // pixels; an <img> tag still shows it.
                  webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.smart_display_rounded,
                    color: c.muted,
                    size: 40,
                  ),
                ),
              ),
              Center(
                child: Container(
                  width: 64,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _youtubeRed.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    external
                        ? Icons.open_in_new_rounded
                        : Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: external ? 24 : 32,
                  ),
                ),
              ),
              if (startAt > Duration.zero)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'From ${formatYoutubeTime(startAt)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 75 s -> "1:15", 3725 s -> "1:02:05".
String formatYoutubeTime(Duration d) {
  final s = d.inSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

class _FullWindowResult {
  final Duration? position;
  final bool playing;

  const _FullWindowResult(this.position, this.playing);
}

/// A YouTube video filling the app window, from [start]. Closing it hands
/// back where the video got to and whether it was playing.
class YoutubeFullWindowPage extends StatefulWidget {
  final YoutubeLink link;
  final Duration start;

  const YoutubeFullWindowPage({
    required this.link,
    required this.start,
    super.key,
  });

  @override
  State<YoutubeFullWindowPage> createState() => _YoutubeFullWindowPageState();
}

class _YoutubeFullWindowPageState extends State<YoutubeFullWindowPage> {
  YoutubePlayerHandle? _handle;
  bool _closing = false;

  static bool get _mobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_mobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  @override
  void dispose() {
    if (_mobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    final h = _handle;
    final result = h == null
        ? null
        : _FullWindowResult(await h.position(), await h.isPlaying());
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final aspect = widget.link.isShort ? 9 / 16 : 16 / 9;
    return PopScope<_FullWindowResult>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                SafeArea(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: aspect,
                      child: YoutubeView(
                        link: widget.link,
                        start: widget.start,
                        onCreated: (h) => _handle = h,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: SafeArea(
                    child: IconButton.filled(
                      tooltip: 'Exit full window (Esc)',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _close,
                      icon: const Icon(Icons.fullscreen_exit_rounded),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: SafeArea(
                    child: IconButton.filled(
                      tooltip: 'Open in YouTube',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => openLink(context, widget.link.url),
                      icon: const Icon(Icons.open_in_new_rounded),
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
