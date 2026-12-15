import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../desktop/background_pause.dart';
import '../diagnostics/media_activity.dart';

/// Original files of custom emoji (MSC2545 image pack images, mxc://
/// reactions), kept in memory.
///
/// Emoji are drawn from their original file rather than a server
/// thumbnail: homeservers (Synapse included) make still thumbnails of
/// GIFs, so an animated emoji would only ever show its first frame.
class EmoteBytes {
  EmoteBytes._();

  /// Rough budget for emoji files held in memory.
  static const _maxBytes = 48 * 1024 * 1024;

  static final _entries = <String, Future<Uint8List>>{};
  static final _sizes = <String, int>{};
  static var _total = 0;

  /// Downloads [mxc]. Concurrent calls for the same file share one request.
  static Future<Uint8List> load(Client client, Uri mxc) {
    final key = mxc.toString();
    final hit = _entries.remove(key);
    if (hit != null) {
      // Re-insert to mark as most recently used.
      _entries[key] = hit;
      return hit;
    }
    final future = () async {
      final media = mxc.pathSegments.firstOrNull;
      if (!mxc.isScheme('mxc') || media == null) {
        throw ArgumentError('Not an mxc:// URI: $mxc');
      }
      final res = await client.getContent(mxc.host, media);
      return res.data;
    }();
    _entries[key] = future;
    future.then(
      (bytes) {
        if (!_entries.containsKey(key)) return;
        _sizes[key] = bytes.length;
        _total += bytes.length;
        while (_total > _maxBytes && _entries.length > 1) {
          final oldest = _entries.keys.first;
          _entries.remove(oldest);
          _total -= _sizes.remove(oldest) ?? 0;
        }
      },
      onError: (_) {
        // Don't cache failures, so a later build can retry.
        _entries.remove(key);
      },
    );
    return future;
  }
}

/// An emoji image [height] logical pixels tall, decoded at the size it's
/// drawn. Animated files (GIF, animated WebP) loop while [animate] is true
/// and the widget is on screen; otherwise they show their first frame.
class EmoteFrames extends StatefulWidget {
  final Uint8List bytes;
  final double height;
  final bool animate;
  final WidgetBuilder errorBuilder;

  const EmoteFrames({
    required this.bytes,
    required this.height,
    required this.animate,
    required this.errorBuilder,
    super.key,
  });

  @override
  State<EmoteFrames> createState() => _EmoteFramesState();
}

class _EmoteFramesState extends State<EmoteFrames> {
  ui.Codec? _codec;
  ui.Image? _frame;
  Duration _frameDuration = Duration.zero;
  Timer? _timer;
  bool _decoding = false;
  bool _failed = false;
  bool _tickerEnabled = true;
  bool _tickerOn = true;
  final _activity = MediaActivityToken(ActiveMediaKind.emote);

  /// Loops hold still while the window is in the background
  /// (Settings > Media > Pause animations in the background).
  void _updateEnabled() =>
      _tickerEnabled = _tickerOn && !BackgroundPause.paused.value;

  void _onBackgroundPause() {
    _updateEnabled();
    _schedule();
  }

  int _decodedHeight = 0;

  /// Bumped when the file or decode size changes, so stale frames drop.
  int _generation = 0;

  bool get _animated => (_codec?.frameCount ?? 0) > 1;

  @override
  void initState() {
    super.initState();
    BackgroundPause.paused.addListener(_onBackgroundPause);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerOn = TickerMode.valuesOf(context).enabled;
    _updateEnabled();
    final px = _targetHeight();
    if (px > _decodedHeight) {
      _close();
      _open(px);
    } else {
      _schedule();
    }
  }

  @override
  void didUpdateWidget(EmoteFrames old) {
    super.didUpdateWidget(old);
    final px = _targetHeight();
    if (!identical(old.bytes, widget.bytes) || px > _decodedHeight) {
      _close();
      _open(px);
    } else if (old.animate != widget.animate) {
      _schedule();
    }
  }

  int _targetHeight() =>
      (widget.height * MediaQuery.devicePixelRatioOf(context)).ceil();

  Future<void> _open(int px) async {
    final gen = ++_generation;
    _decodedHeight = px;
    try {
      final codec = await ui.instantiateImageCodec(
        widget.bytes,
        targetHeight: px,
        allowUpscaling: false,
      );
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
    _generation++;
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
      setState(() {
        _frame?.dispose();
        _frame = info.image;
        _frameDuration = info.duration;
      });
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

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final live =
        widget.animate && _tickerEnabled && _animated && _frame != null;
    _activity.active = live;
    if (!live) return;
    // Browsers treat very short delays (often 0 in old GIFs) as 100 ms.
    final ms = _frameDuration.inMilliseconds;
    final delay = Duration(milliseconds: ms <= 10 ? 100 : math.max(ms, 20));
    _timer = Timer(delay, _nextFrame);
  }

  @override
  void dispose() {
    BackgroundPause.paused.removeListener(_onBackgroundPause);
    _close();
    _activity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.errorBuilder(context);
    final frame = _frame;
    if (frame == null) return SizedBox.square(dimension: widget.height);
    final width = frame.height == 0
        ? widget.height
        : widget.height * frame.width / frame.height;
    return RawImage(
      image: frame,
      height: widget.height,
      // Very wide images are squeezed to at most three squares.
      width: math.min(width, widget.height * 3),
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
  }
}
