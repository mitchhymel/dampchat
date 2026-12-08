import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:video_player/video_player.dart';

import '../theme/dampchat_theme.dart';
import 'audio_focus.dart';
import 'media_cache.dart';
import 'media_info.dart';
import 'platform/video_source.dart';
import 'save_attachment.dart';
import '../widgets/hover_ink.dart';

/// Extensible-events audio block (MSC1767) that Element and FluffyChat put
/// on audio messages, holding the duration and, for voice messages, a
/// waveform (MSC3246).
const _msc1767Audio = 'org.matrix.msc1767.audio';

/// Marks an audio message as a recorded voice message (MSC3245).
const _msc3245Voice = 'org.matrix.msc3245.voice';

extension AudioInfo on Event {
  Map<String, Object?> get _audioBlock {
    final block = content[_msc1767Audio];
    return block is Map ? block.cast<String, Object?>() : const {};
  }

  /// Whether this is a recorded voice message rather than an audio file.
  bool get isVoiceMessage => content.containsKey(_msc3245Voice);

  /// Duration from `info.duration`, else from the MSC1767 audio block.
  Duration? get audioDuration {
    final d = mediaDuration;
    if (d != null) return d;
    final ms = _audioBlock['duration'];
    if (ms is num && ms > 0) return Duration(milliseconds: ms.round());
    return null;
  }

  /// The waveform the sender attached, scaled to 0..1, or null. Senders use
  /// 0..1024 per the MSC, but some send 0..256 or similar, so normalise to
  /// the loudest sample.
  List<double>? get audioWaveform {
    final raw = _audioBlock['waveform'];
    if (raw is! List || raw.length < 2) return null;
    final values = raw.whereType<num>().map((v) => v.toDouble()).toList();
    if (values.length < 2) return null;
    final peak = values.reduce(math.max);
    if (peak <= 0) return null;
    return [for (final v in values) (v / peak).clamp(0.0, 1.0)];
  }
}

/// File extensions for audio types, so the temp file the native players
/// open has one they recognise even when the sender's file name has none.
const _audioExtensions = {
  'audio/ogg': '.ogg',
  'audio/opus': '.opus',
  'audio/mpeg': '.mp3',
  'audio/mp3': '.mp3',
  'audio/mp4': '.m4a',
  'audio/x-m4a': '.m4a',
  'audio/aac': '.aac',
  'audio/wav': '.wav',
  'audio/x-wav': '.wav',
  'audio/wave': '.wav',
  'audio/webm': '.webm',
  'audio/flac': '.flac',
  'audio/x-flac': '.flac',
};

String _playableName(Event e) {
  final name = e.mediaFileName;
  final dot = name.lastIndexOf('.');
  if (dot > 0 && dot >= name.length - 6) return name;
  final mime = e.attachmentMimetype.split(';').first.trim().toLowerCase();
  return '$name${_audioExtensions[mime] ?? '.ogg'}';
}

const _speeds = [1.0, 1.5, 2.0];

/// An inline player for an m.audio message: play / pause, a waveform (when
/// the sender attached one) or seek bar, elapsed / total time, playback
/// speed, and download. Encrypted audio is decrypted in memory and played
/// from a temp file (native) or blob: URL (web).
class AudioMessage extends StatefulWidget {
  final Event event;

  const AudioMessage({required this.event, super.key});

  @override
  State<AudioMessage> createState() => _AudioMessageState();
}

class _AudioMessageState extends State<AudioMessage> {
  VideoPlayerController? _controller;
  bool _loading = false;
  bool _saving = false;
  String? _error;
  double _speed = 1;

  /// Where the user dragged the waveform, shown until the player catches up.
  double? _scrubFraction;

  @override
  void didUpdateWidget(AudioMessage old) {
    super.didUpdateWidget(old);
    if (old.event.eventId != widget.event.eventId) {
      _release();
      _error = null;
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  void _release() {
    AudioFocus.release(this);
    final ctl = _controller;
    _controller = null;
    ctl?.removeListener(_onTick);
    ctl?.dispose();
  }

  void _onTick() {
    final ctl = _controller;
    if (ctl == null || !mounted) return;
    final v = ctl.value;
    if (v.hasError) {
      Logs().w('Audio playback failed', v.errorDescription);
      _release();
      setState(() => _error = "Can't play this audio here");
      return;
    }
    if (v.isInitialized &&
        !v.isPlaying &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 200)) {
      // Finished: back to the start, ready to play again.
      ctl.pause();
      ctl.seekTo(Duration.zero);
      AudioFocus.release(this);
    }
    setState(() {});
  }

  Future<VideoPlayerController?> _ensureController() async {
    final existing = _controller;
    if (existing != null) return existing;
    if (_loading) return null;
    final e = widget.event;
    setState(() {
      _loading = true;
      _error = null;
    });
    VideoPlayerController? ctl;
    try {
      final file = await MediaCache.load(e);
      if (!mounted || widget.event.eventId != e.eventId) return null;
      ctl = await videoControllerFromBytes(
        file.bytes,
        name: _playableName(e),
        mimeType: e.attachmentMimetype.isEmpty
            ? 'audio/ogg'
            : e.attachmentMimetype,
      );
      await ctl.initialize();
      if (!mounted || widget.event.eventId != e.eventId) {
        ctl.dispose();
        return null;
      }
      if (_speed != 1) await ctl.setPlaybackSpeed(_speed);
      ctl.addListener(_onTick);
      _controller = ctl;
      return ctl;
    } catch (err) {
      Logs().w('Audio load failed', err);
      ctl?.dispose();
      if (mounted) {
        setState(() => _error = _describe(err));
      }
      return null;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _describe(Object err) {
    final s = err.toString().toLowerCase();
    if (s.contains('decrypt') || s.contains('download')) {
      return "Couldn't load audio";
    }
    return "Can't play this audio here";
  }

  Future<void> _play() async {
    AudioFocus.claim(this, _pause);
    final ctl = await _ensureController();
    if (ctl == null || !mounted) return;
    // Another clip may have started while this one loaded.
    if (!AudioFocus.holds(this)) return;
    await ctl.play();
  }

  void _pause() {
    _controller?.pause();
    AudioFocus.release(this);
    if (mounted) setState(() {});
  }

  Future<void> _seekToFraction(double fraction, {bool play = false}) async {
    final ctl = _controller ?? await _ensureController();
    if (ctl == null || !mounted) return;
    final total = ctl.value.duration;
    if (total <= Duration.zero) return;
    await ctl.seekTo(total * fraction.clamp(0.0, 1.0));
    if (play && !ctl.value.isPlaying) await _play();
  }

  Future<void> _cycleSpeed() async {
    final next = _speeds[(_speeds.indexOf(_speed) + 1) % _speeds.length];
    setState(() => _speed = next);
    try {
      await _controller?.setPlaybackSpeed(next);
    } catch (err) {
      Logs().w('Playback speed not supported', err);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await saveAttachment(context, widget.event);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _speedLabel(double s) =>
      '${s == s.roundToDouble() ? s.toInt() : s}×';

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final e = widget.event;
    final v = _controller?.value;
    final playing = v?.isPlaying ?? false;
    final total = (v != null && v.isInitialized && v.duration > Duration.zero)
        ? v.duration
        : e.audioDuration;
    final position = v?.position ?? Duration.zero;
    final fraction =
        _scrubFraction ??
        (total == null || total <= Duration.zero
            ? 0.0
            : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0));
    final waveform = e.audioWaveform;
    final voice = e.isVoiceMessage;
    final size = e.mediaSize;
    final started = v != null && (position > Duration.zero || playing);

    final title = voice ? 'Voice message' : e.mediaFileName;
    final timeText =
        _error ??
        (started
            ? '${formatDuration(position)}${total == null ? '' : ' / ${formatDuration(total)}'}'
            : total == null
            ? null
            : formatDuration(total));
    final details = [
      ?timeText,
      if (size != null && _error == null) formatBytes(size),
    ].join('  ·  ');

    Widget seekBar;
    if (waveform != null) {
      seekBar = _Waveform(
        samples: waveform,
        progress: fraction,
        played: c.accent,
        unplayed: c.muted.withValues(alpha: 0.45),
        enabled: _error == null,
        onScrub: (f) => setState(() => _scrubFraction = f),
        onSeek: (f) {
          setState(() => _scrubFraction = null);
          _seekToFraction(f, play: true);
        },
      );
    } else {
      seekBar = SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          activeTrackColor: c.accent,
          thumbColor: c.accent,
          inactiveTrackColor: c.selected,
        ),
        child: SizedBox(
          height: 28,
          child: Slider(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            value: fraction,
            onChanged: _error != null
                ? null
                : (f) => setState(() => _scrubFraction = f),
            onChangeEnd: _error != null
                ? null
                : (f) {
                    setState(() => _scrubFraction = null);
                    _seekToFraction(f, play: _controller == null);
                  },
          ),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 400),
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
      decoration: BoxDecoration(
        color: c.sidebar,
        border: Border.all(color: c.divider),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 40,
            child: _loading
                ? Padding(
                    padding: const EdgeInsets.all(10),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.accent,
                    ),
                  )
                : IconButton.filled(
                    tooltip: playing ? 'Pause' : 'Play',
                    padding: EdgeInsets.zero,
                    iconSize: 26,
                    style: IconButton.styleFrom(
                      backgroundColor: c.accent,
                      foregroundColor: c.onAccent,
                    ),
                    onPressed: !e.status.isSent
                        ? null
                        : playing
                        ? _pause
                        : _play,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (voice)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.mic_rounded,
                          size: 14,
                          color: c.muted,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                seekBar,
                Text(
                  details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _error != null ? c.danger : c.muted,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Playback speed',
            child: InkWell(
              mouseCursor: clickCursor,
              borderRadius: BorderRadius.circular(6),
              onTap: _error == null ? _cycleSpeed : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  _speedLabel(_speed),
                  style: TextStyle(
                    color: _speed == 1 ? c.muted : c.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          _saving
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  tooltip: 'Download',
                  icon: Icon(Icons.download_rounded, color: c.muted),
                  onPressed: e.status.isSent ? _save : null,
                ),
        ],
      ),
    );
  }
}

/// Bars of a voice message's waveform. Played bars are coloured; tap or
/// drag to seek.
class _Waveform extends StatelessWidget {
  final List<double> samples;
  final double progress;
  final Color played;
  final Color unplayed;
  final bool enabled;
  final ValueChanged<double> onScrub;
  final ValueChanged<double> onSeek;

  const _Waveform({
    required this.samples,
    required this.progress,
    required this.played,
    required this.unplayed,
    required this.enabled,
    required this.onScrub,
    required this.onSeek,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double at(Offset p) => (p.dx / width).clamp(0.0, 1.0);
        return Semantics(
          slider: true,
          value: '${(progress * 100).round()}%',
          child: MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: enabled ? (d) => onSeek(at(d.localPosition)) : null,
              onHorizontalDragUpdate: enabled
                  ? (d) => onScrub(at(d.localPosition))
                  : null,
              onHorizontalDragEnd: enabled ? (_) => onSeek(progress) : null,
              child: SizedBox(
                width: width,
                height: 28,
                child: CustomPaint(
                  painter: _WaveformPainter(
                    samples: samples,
                    progress: progress,
                    played: played,
                    unplayed: unplayed,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> samples;
  final double progress;
  final Color played;
  final Color unplayed;

  _WaveformPainter({
    required this.samples,
    required this.progress,
    required this.played,
    required this.unplayed,
  });

  static const _bar = 3.0;
  static const _gap = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(1, ((size.width + _gap) / (_bar + _gap)).floor());
    final paint = Paint()..strokeCap = StrokeCap.round;
    final mid = size.height / 2;
    for (var i = 0; i < count; i++) {
      // Average the samples that fall into this bar.
      final from = (i * samples.length / count).floor();
      final to = math.max(from + 1, ((i + 1) * samples.length / count).floor());
      var sum = 0.0;
      for (var j = from; j < to && j < samples.length; j++) {
        sum += samples[j];
      }
      final level = sum / (to - from);
      final h = math.max(_bar, level * (size.height - 4));
      final x = i * (_bar + _gap) + _bar / 2;
      paint
        ..color = (i + 0.5) / count <= progress ? played : unplayed
        ..strokeWidth = _bar;
      canvas.drawLine(
        Offset(x, mid - h / 2 + _bar / 2),
        Offset(x, mid + h / 2 - _bar / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      old.samples != samples ||
      old.played != played ||
      old.unplayed != unplayed;
}
