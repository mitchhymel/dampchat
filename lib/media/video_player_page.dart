import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:video_player/video_player.dart';

import '../diagnostics/media_activity.dart';
import 'media_cache.dart';
import 'media_info.dart';
import 'media_top_bar.dart';
import 'platform/video_source.dart';
import 'save_attachment.dart';
import '../widgets/hover_ink.dart';

/// Remembered across videos for this app run, like most players do.
bool _muted = false;
double _volume = 1;

/// Full-screen video player with play/pause, seeking, mute and volume.
///
/// Keyboard: Space/K play-pause, M mute, ←/→ seek 5 s, J/L seek 10 s,
/// ↑/↓ volume, Esc close.
class VideoPlayerPage extends StatefulWidget {
  final Event event;

  /// Focus for the player's keyboard shortcuts, so a pager can move focus
  /// to the page it shows.
  final FocusNode? focusNode;

  /// Behind the video. A pager that paints its own passes transparent.
  final Color background;

  /// Whether the controls may show; off while the page is dragged away.
  final bool showChrome;

  const VideoPlayerPage({
    required this.event,
    this.focusNode,
    this.background = Colors.black,
    this.showChrome = true,
    super.key,
  });

  static Future<void> open(BuildContext context, Event event) {
    return Navigator.of(context).push(
      // Opaque, so the chat underneath (which may hold <video> platform
      // views on web) stops painting once the viewer is up.
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 150),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, _, _) => VideoPlayerPage(event: event),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  VideoPlayerController? _controller;
  Object? _error;
  bool _controlsVisible = true;
  bool _saving = false;
  Timer? _hideTimer;
  final _open = MediaActivityToken(ActiveMediaKind.videoOpen);
  final _playing = MediaActivityToken(ActiveMediaKind.videoPlaying);

  /// While dragging the seek bar, the position the thumb is at.
  double? _scrubMs;

  Event get event => widget.event;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      // Shares the download with the inline preview if it's fetching the
      // same file.
      final file = await MediaCache.load(event);
      if (!mounted) return;
      final controller = await videoControllerFromBytes(
        file.bytes,
        name: file.name,
        mimeType: file.mimeType,
      );
      if (!mounted) {
        controller.dispose();
        return;
      }
      await controller.initialize();
      if (!mounted) {
        controller.dispose();
        return;
      }
      await controller.setVolume(_muted ? 0 : _volume);
      controller.addListener(_onTick);
      setState(() => _controller = controller);
      _open.active = true;
      await controller.play();
      _scheduleHide();
    } catch (e, s) {
      Logs().w('Could not play video', e, s);
      if (mounted) setState(() => _error = e);
    }
  }

  void _onTick() {
    if (!mounted) return;
    final c = _controller!;
    _playing.active = c.value.isPlaying;
    // Show the controls again when playback ends.
    if (c.value.isCompleted && !_controlsVisible) {
      setState(() => _controlsVisible = true);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    _open.dispose();
    _playing.dispose();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      final c = _controller;
      if (mounted && c != null && c.value.isPlaying && _scrubMs == null) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  /// Any interaction shows the controls and restarts the hide timer.
  void _poke() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      _hideTimer?.cancel();
      setState(() => _controlsVisible = true);
    } else {
      if (c.value.isCompleted ||
          c.value.position >=
              c.value.duration - const Duration(milliseconds: 200)) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
      _scheduleHide();
    }
  }

  Future<void> _toggleMute() async {
    _muted = !_muted;
    if (!_muted && _volume == 0) _volume = 1;
    await _controller?.setVolume(_muted ? 0 : _volume);
    _poke();
    setState(() {});
  }

  Future<void> _setVolume(double v) async {
    _volume = v;
    _muted = v == 0;
    await _controller?.setVolume(v);
    _poke();
    setState(() {});
  }

  Future<void> _seekBy(Duration delta) async {
    final c = _controller;
    if (c == null) return;
    var target = c.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (target > c.value.duration) target = c.value.duration;
    await c.seekTo(target);
    _poke();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await saveAttachment(context, event);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sender = event.senderFromMemoryOrFallback.calcDisplayname();
    final time = MaterialLocalizations.of(context)
        .formatMediumDate(event.originServerTs);
    final c = _controller;

    Widget video;
    if (_error != null) {
      video = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 40),
            const SizedBox(height: 8),
            const Text(
              "This video can't be played.",
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(onPressed: _load, child: const Text('Retry')),
                TextButton(onPressed: _save, child: const Text('Save file')),
              ],
            ),
          ],
        ),
      );
    } else if (c == null) {
      final total = event.mediaSize;
      video = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white70),
            if (total != null) ...[
              const SizedBox(height: 12),
              Text(
                'Loading ${formatBytes(total)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ],
        ),
      );
    } else {
      video = Center(
        child: AspectRatio(
          aspectRatio: c.value.aspectRatio,
          child: VideoPlayer(c),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.keyK): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _seekBy(const Duration(seconds: -5)),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _seekBy(const Duration(seconds: 5)),
        const SingleActivator(LogicalKeyboardKey.keyJ): () =>
            _seekBy(const Duration(seconds: -10)),
        const SingleActivator(LogicalKeyboardKey.keyL): () =>
            _seekBy(const Duration(seconds: 10)),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _setVolume((_muted ? 0.1 : _volume + 0.1).clamp(0.0, 1.0)),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _setVolume(((_muted ? 0.0 : _volume) - 0.1).clamp(0.0, 1.0)),
      },
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: true,
        child: Scaffold(
          backgroundColor: widget.background,
          body: MouseRegion(
            onHover: (_) => _poke(),
            cursor: _controlsVisible
                ? MouseCursor.defer
                : SystemMouseCursors.none,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_controlsVisible && (c?.value.isPlaying ?? false)) {
                        _hideTimer?.cancel();
                        setState(() => _controlsVisible = false);
                      } else {
                        _poke();
                      }
                    },
                    onDoubleTap: _togglePlay,
                    child: video,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: _Fade(
                    visible: widget.showChrome && (_controlsVisible || c == null),
                    child: MediaTopBar(
                      title: event.mediaFileName,
                      subtitle: '$sender · $time',
                      actions: [
                        _saving
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: 'Save',
                                color: Colors.white,
                                onPressed: _save,
                                icon: const Icon(Icons.download_rounded),
                              ),
                      ],
                    ),
                  ),
                ),
                if (c != null) ...[
                  Center(
                    child: _Fade(
                      visible:
                          widget.showChrome &&
                          _controlsVisible &&
                          !c.value.isPlaying,
                      child: _BigPlayButton(onPressed: _togglePlay),
                    ),
                  ),
                  if (c.value.isBuffering)
                    const Center(
                      child: CircularProgressIndicator(color: Colors.white70),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _Fade(
                      visible: widget.showChrome && _controlsVisible,
                      child: _ControlBar(
                        controller: c,
                        muted: _muted,
                        volume: _volume,
                        scrubMs: _scrubMs,
                        onTogglePlay: _togglePlay,
                        onToggleMute: _toggleMute,
                        onVolume: _setVolume,
                        onScrubStart: (ms) {
                          _hideTimer?.cancel();
                          setState(() => _scrubMs = ms);
                        },
                        onScrub: (ms) => setState(() => _scrubMs = ms),
                        onScrubEnd: (ms) async {
                          await c.seekTo(Duration(milliseconds: ms.round()));
                          if (mounted) setState(() => _scrubMs = null);
                          _scheduleHide();
                        },
                      ),
                    ),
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

class _Fade extends StatelessWidget {
  final bool visible;
  final Widget child;

  const _Fade({required this.visible, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: visible ? 1 : 0,
    duration: const Duration(milliseconds: 180),
    child: IgnorePointer(ignoring: !visible, child: child),
  );
}

class _BigPlayButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _BigPlayButton({required this.onPressed});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black.withValues(alpha: 0.55),
    shape: const CircleBorder(),
    child: InkWell(
      mouseCursor: clickCursor,
      customBorder: const CircleBorder(),
      onTap: onPressed,
      child: const Padding(
        padding: EdgeInsets.all(14),
        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 48),
      ),
    ),
  );
}

class _ControlBar extends StatelessWidget {
  final VideoPlayerController controller;
  final bool muted;
  final double volume;
  final double? scrubMs;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleMute;
  final ValueChanged<double> onVolume;
  final ValueChanged<double> onScrubStart;
  final ValueChanged<double> onScrub;
  final ValueChanged<double> onScrubEnd;

  const _ControlBar({
    required this.controller,
    required this.muted,
    required this.volume,
    required this.scrubMs,
    required this.onTogglePlay,
    required this.onToggleMute,
    required this.onVolume,
    required this.onScrubStart,
    required this.onScrub,
    required this.onScrubEnd,
  });

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    final durationMs = value.duration.inMilliseconds.toDouble();
    final positionMs =
        scrubMs ??
        value.position.inMilliseconds.toDouble().clamp(0, durationMs);
    final bufferedMs = value.buffered.isEmpty
        ? 0.0
        : value.buffered.last.end.inMilliseconds.toDouble();
    final accent = Theme.of(context).colorScheme.primary;
    final wide = MediaQuery.sizeOf(context).width >= 600;

    final sliderTheme = SliderTheme.of(context).copyWith(
      trackHeight: 3,
      activeTrackColor: accent,
      inactiveTrackColor: Colors.white24,
      secondaryActiveTrackColor: Colors.white54,
      thumbColor: accent,
      overlayColor: accent.withValues(alpha: 0.2),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xCC000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 24, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: sliderTheme,
                child: Slider(
                  value: durationMs <= 0 ? 0 : positionMs.toDouble(),
                  secondaryTrackValue: durationMs <= 0
                      ? null
                      : bufferedMs.clamp(0, durationMs),
                  max: durationMs <= 0 ? 1 : durationMs,
                  onChangeStart: durationMs <= 0 ? null : onScrubStart,
                  onChanged: durationMs <= 0 ? null : onScrub,
                  onChangeEnd: durationMs <= 0 ? null : onScrubEnd,
                ),
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: value.isPlaying ? 'Pause' : 'Play',
                    color: Colors.white,
                    onPressed: onTogglePlay,
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : value.isCompleted
                          ? Icons.replay_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  IconButton(
                    tooltip: muted ? 'Unmute' : 'Mute',
                    color: Colors.white,
                    onPressed: onToggleMute,
                    icon: Icon(
                      muted || volume == 0
                          ? Icons.volume_off_rounded
                          : volume < 0.5
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                    ),
                  ),
                  if (wide)
                    SizedBox(
                      width: 110,
                      child: SliderTheme(
                        data: sliderTheme,
                        child: Slider(
                          value: muted ? 0 : volume,
                          onChanged: onVolume,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  Text(
                    '${formatDuration(Duration(milliseconds: positionMs.round()))} / ${formatDuration(value.duration)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  PopupMenuButton<double>(
                    tooltip: 'Playback speed',
                    initialValue: value.playbackSpeed,
                    onSelected: controller.setPlaybackSpeed,
                    itemBuilder: (_) => [
                      for (final s in const [0.5, 1.0, 1.25, 1.5, 2.0])
                        PopupMenuItem(value: s, child: Text('${s}x')),
                    ],
                    child: ClickCursor(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Text(
                          '${value.playbackSpeed}x',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: value.isLooping ? 'Loop on' : 'Loop off',
                    color: value.isLooping ? accent : Colors.white,
                    onPressed: () => controller.setLooping(!value.isLooping),
                    icon: const Icon(Icons.repeat_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
