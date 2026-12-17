import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../desktop/background_pause.dart';
import '../diagnostics/media_activity.dart';

/// Plays an animated image (GIF, animated WebP) from [bytes] on repeat,
/// whatever loop count the file asks for. Tapping it plays or pauses.
///
/// Decodes one frame at a time like [Image] does, but keeps playback in
/// our hands so it can be paused on the current frame and always loops.
/// Stops while its route is covered or scrolled out of a [TickerMode].
///
/// On Windows, Settings > Media > GIF playback can keep it still until the
/// mouse is over it or it's clicked ([GifPlayback.inlinePlay]).
class GifPlayer extends StatefulWidget {
  final Uint8List bytes;

  /// Start playing straight away (if [GifPlayback] allows). Changing it
  /// plays or pauses.
  final bool autoplay;

  final BoxFit fit;

  /// The image's size in pixels, once known.
  final ValueChanged<Size>? onSize;

  /// Built when the bytes aren't an image we can decode.
  final WidgetBuilder? errorBuilder;

  const GifPlayer({
    required this.bytes,
    this.autoplay = true,
    this.fit = BoxFit.cover,
    this.onSize,
    this.errorBuilder,
    super.key,
  });

  @override
  State<GifPlayer> createState() => _GifPlayerState();
}

class _GifPlayerState extends State<GifPlayer> {
  ui.Codec? _codec;
  ui.Image? _frame;
  Duration _frameDuration = Duration.zero;
  Timer? _timer;
  bool _decoding = false;
  bool _failed = false;
  late bool _playing = _autoplay;

  /// The mouse is over it and [GifPlayback.hoverToPlay] is on.
  bool _hovered = false;

  /// Clicked to pause while hovered: don't play again until the mouse
  /// leaves.
  bool _hoverMuted = false;

  bool get _autoplay => widget.autoplay && GifPlayback.inlinePlay;

  bool get _showing => _playing || (_hovered && !_hoverMuted);

  void _onPlaybackLevel() {
    if (!mounted) return;
    setState(() => _playing = _autoplay);
    _schedule();
  }

  void _setHovered(bool v) {
    if (_hovered == v || !mounted) return;
    setState(() {
      _hovered = v;
      if (!v) _hoverMuted = false;
    });
    _schedule();
  }

  bool _tickerEnabled = true;
  bool _tickerOn = true;
  final _activity = MediaActivityToken(ActiveMediaKind.gif);

  /// Loops hold still while the window is in the background or a message
  /// list scrolls (Settings > Media).
  void _updateEnabled() =>
      _tickerEnabled = _tickerOn && !BackgroundPause.loopsPaused.value;

  void _onBackgroundPause() {
    _updateEnabled();
    _schedule();
  }

  /// Bumped when the bytes change, so frames of the old file are dropped.
  int _generation = 0;

  bool get _animated => (_codec?.frameCount ?? 0) > 1;

  @override
  void initState() {
    super.initState();
    BackgroundPause.loopsPaused.addListener(_onBackgroundPause);
    GifPlayback.level.addListener(_onPlaybackLevel);
    _open();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerOn = TickerMode.valuesOf(context).enabled;
    _updateEnabled();
    _schedule();
  }

  @override
  void didUpdateWidget(GifPlayer old) {
    super.didUpdateWidget(old);
    if (!identical(old.bytes, widget.bytes)) {
      _close();
      _open();
    }
    if (old.autoplay != widget.autoplay) {
      _playing = _autoplay;
      _schedule();
    }
  }

  Future<void> _open() async {
    final gen = ++_generation;
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      if (!mounted || gen != _generation) {
        codec.dispose();
        return;
      }
      _codec = codec;
      await _nextFrame();
    } catch (_) {
      if (mounted && gen == _generation) setState(() => _failed = true);
    }
  }

  void _close() {
    _timer?.cancel();
    _timer = null;
    _activity.active = false;
    _codec?.dispose();
    _codec = null;
    _frame?.dispose();
    _frame = null;
    _failed = false;
    _decoding = false;
  }

  Future<void> _nextFrame() async {
    final codec = _codec;
    if (codec == null || _decoding) return;
    _decoding = true;
    final gen = _generation;
    try {
      // Wraps back to the first frame after the last, so this loops.
      final info = await codec.getNextFrame();
      if (!mounted || gen != _generation) {
        info.image.dispose();
        return;
      }
      final first = _frame == null;
      setState(() {
        _frame?.dispose();
        _frame = info.image;
        _frameDuration = info.duration;
      });
      if (first) {
        widget.onSize?.call(
          Size(info.image.width.toDouble(), info.image.height.toDouble()),
        );
      }
    } catch (_) {
      if (mounted && gen == _generation && _frame == null) {
        setState(() => _failed = true);
      }
      return;
    } finally {
      if (gen == _generation) _decoding = false;
    }
    _schedule();
  }

  /// Queues the next frame if playing and on screen.
  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final live = _showing && _tickerEnabled && _animated && _frame != null;
    _activity.active = live;
    if (!live) return;
    // Browsers treat very short delays (often 0 in old GIFs) as 100 ms.
    final ms = _frameDuration.inMilliseconds;
    final delay = Duration(milliseconds: ms <= 10 ? 100 : math.max(ms, 20));
    _timer = Timer(delay, _nextFrame);
  }

  void _toggle() {
    setState(() {
      if (_playing) {
        // Pause, and stay paused while the mouse is still over it.
        _playing = false;
        _hoverMuted = _hovered;
      } else {
        // Playing only because it's hovered (or not at all): keep it
        // playing after the mouse leaves.
        _playing = true;
        _hoverMuted = false;
      }
    });
    _schedule();
  }

  @override
  void dispose() {
    BackgroundPause.loopsPaused.removeListener(_onBackgroundPause);
    GifPlayback.level.removeListener(_onPlaybackLevel);
    _generation++;
    _close();
    _activity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return widget.errorBuilder?.call(context) ?? const SizedBox.shrink();
    }
    final frame = _frame;
    if (frame == null) return const SizedBox.expand();
    final image = RawImage(
      image: frame,
      fit: widget.fit,
      filterQuality: FilterQuality.medium,
    );
    if (!_animated) return SizedBox.expand(child: image);
    return Semantics(
      button: true,
      label: _playing ? 'Pause GIF' : 'Play GIF',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: GifPlayback.hoverToPlay ? (_) => _setHovered(true) : null,
        onExit: GifPlayback.hoverToPlay ? (_) => _setHovered(false) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: Stack(
            fit: StackFit.expand,
            children: [
              image,
              if (!_showing)
                Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 32,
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
