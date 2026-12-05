import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../formatting/links.dart';
import '../theme/dampchat_theme.dart';
import 'music_links.dart';
import 'platform/music_embed.dart';

const _cardWidth = 400.0;

/// A card under a message for a Spotify, Apple Music or YouTube Music
/// link: cover art, song, artist and album, and play / pause / stop for
/// the service's preview clip. On web it's the service's own player.
/// Shows nothing if the link can't be loaded (the message still has the
/// link).
class MusicCard extends StatefulWidget {
  final MusicLink link;

  const MusicCard({required this.link, super.key});

  @override
  State<MusicCard> createState() => _MusicCardState();
}

class _MusicCardState extends State<MusicCard> {
  Future<MusicPreview>? _preview;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _preview = MusicPreviewCache.load(widget.link);
  }

  @override
  void didUpdateWidget(MusicCard old) {
    super.didUpdateWidget(old);
    if (old.link != widget.link && !kIsWeb) {
      _preview = MusicPreviewCache.load(widget.link);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    if (kIsWeb) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _cardWidth),
          child: MusicEmbed(uri: link.embedUri, height: link.embedHeight),
        ),
      );
    }
    return FutureBuilder<MusicPreview>(
      future: _preview,
      builder: (context, snap) {
        if (snap.hasError) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _cardWidth),
            child: _Card(link: link, preview: snap.data),
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final MusicLink link;

  /// Null while loading.
  final MusicPreview? preview;

  const _Card({required this.link, required this.preview});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final p = preview;
    final details = <String>[
      if (p?.artist case final a? when a.isNotEmpty) a,
      if (p != null && p.album != null && p.album != p.title) p.album!,
    ];
    final kindLabel = switch (link.kind) {
      MusicKind.song => 'Song',
      MusicKind.album => 'Album',
      MusicKind.playlist => 'Playlist',
    };
    final count = p?.trackCount;
    return Semantics(
      container: true,
      label: p == null
          ? '${link.service.label} link'
          : '${link.service.label} $kindLabel: ${p.title}'
                '${details.isEmpty ? '' : ', ${details.join(', ')}'}',
      child: Container(
        decoration: BoxDecoration(
          color: c.input,
          borderRadius: BorderRadius.circular(12),
          border: Border(
            left: BorderSide(color: _brand(link.service), width: 4),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(10, 10, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Artwork(uri: p?.artwork),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          link.service.label,
                          kindLabel,
                          if (count != null && count > 0)
                            '$count ${count == 1 ? 'song' : 'songs'}',
                        ].join(' · '),
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      if (p == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.muted,
                            ),
                          ),
                        )
                      else ...[
                        Text(
                          p.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        for (final d in details)
                          Text(
                            d,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: d == p.artist ? c.text : c.muted,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Open in ${link.service.label}',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: c.muted,
                  onPressed: () => openLink(context, link.url),
                  icon: const Icon(Icons.open_in_new_rounded),
                ),
              ],
            ),
            if (p != null) ...[
              const SizedBox(height: 6),
              if (p.previewAudio case final audio?)
                _PreviewPlayer(
                  audio: audio,
                  label: p.previewTrack == null
                      ? null
                      : 'Preview: ${p.previewTrack}',
                )
              else
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 2),
                  child: Text(
                    link.service == MusicService.youtubeMusic
                        ? 'Open in YouTube Music to listen'
                        : 'No preview available',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static Color _brand(MusicService s) => switch (s) {
    MusicService.spotify => const Color(0xFF1DB954),
    MusicService.appleMusic => const Color(0xFFFA2D48),
    MusicService.youtubeMusic => const Color(0xFFFF0033),
  };
}

class _Artwork extends StatelessWidget {
  final Uri? uri;

  const _Artwork({required this.uri});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final placeholder = Icon(
      Icons.music_note_rounded,
      color: c.muted,
      size: 32,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 84,
        height: 84,
        color: c.selected,
        alignment: Alignment.center,
        child: uri == null
            ? placeholder
            : Image.network(
                uri.toString(),
                width: 84,
                height: 84,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// Play / pause / stop and a seek bar for a preview clip. Only one clip
/// plays at a time: starting one pauses any other.
class _PreviewPlayer extends StatefulWidget {
  final Uri audio;
  final String? label;

  const _PreviewPlayer({required this.audio, this.label});

  @override
  State<_PreviewPlayer> createState() => _PreviewPlayerState();
}

class _PreviewPlayerState extends State<_PreviewPlayer> {
  /// The clip playing now, anywhere in the app.
  static _PreviewPlayerState? _playing;

  VideoPlayerController? _controller;
  bool _loading = false;
  bool _failed = false;

  @override
  void didUpdateWidget(_PreviewPlayer old) {
    super.didUpdateWidget(old);
    if (old.audio != widget.audio) _release();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  void _release() {
    if (identical(_playing, this)) _playing = null;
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
      _failed = true;
      _release();
    } else if (v.isInitialized &&
        !v.isPlaying &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 200)) {
      // Finished: back to the start, ready to play again.
      ctl.pause();
      ctl.seekTo(Duration.zero);
      if (identical(_playing, this)) _playing = null;
    }
    setState(() {});
  }

  Future<void> _play() async {
    final other = _playing;
    if (other != null && !identical(other, this)) other._pause();
    _playing = this;
    var ctl = _controller;
    if (ctl == null) {
      setState(() {
        _loading = true;
        _failed = false;
      });
      ctl = VideoPlayerController.networkUrl(
        widget.audio,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _controller = ctl;
      try {
        await ctl.initialize();
      } catch (_) {
        if (identical(_controller, ctl)) {
          _release();
          if (mounted) setState(() => _failed = true);
        }
        return;
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      if (!identical(_controller, ctl) || !mounted) return;
      ctl.addListener(_onTick);
      // Another card may have started while this one loaded.
      if (!identical(_playing, this)) return;
    }
    await ctl.play();
  }

  void _pause() {
    _controller?.pause();
    if (identical(_playing, this)) _playing = null;
  }

  void _stop() {
    final ctl = _controller;
    if (ctl == null) return;
    ctl.pause();
    ctl.seekTo(Duration.zero);
    if (identical(_playing, this)) _playing = null;
  }

  static String _time(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final v = _controller?.value;
    final playing = v?.isPlaying ?? false;
    final duration = (v != null && v.isInitialized) ? v.duration : null;
    final position = v?.position ?? Duration.zero;
    final started = position > Duration.zero || playing;
    final max = duration?.inMilliseconds.toDouble() ?? 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Text(
              widget.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ),
        Row(
          children: [
            SizedBox.square(
              dimension: 36,
              child: _loading
                  ? Padding(
                      padding: const EdgeInsets.all(9),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.accent,
                      ),
                    )
                  : IconButton.filled(
                      tooltip: playing ? 'Pause preview' : 'Play preview',
                      padding: EdgeInsets.zero,
                      iconSize: 22,
                      style: IconButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: c.onAccent,
                      ),
                      onPressed: playing ? _pause : _play,
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
            ),
            IconButton(
              tooltip: 'Stop preview',
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              color: c.muted,
              onPressed: started ? _stop : null,
              icon: const Icon(Icons.stop_rounded),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                  activeTrackColor: c.accent,
                  thumbColor: c.accent,
                  inactiveTrackColor: c.selected,
                ),
                child: Slider(
                  value: position.inMilliseconds.toDouble().clamp(0, max),
                  max: max,
                  onChanged: duration == null
                      ? null
                      : (ms) => _controller?.seekTo(
                          Duration(milliseconds: ms.round()),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                _failed
                    ? "Can't play"
                    : '${_time(position)} / ${_time(duration ?? const Duration(seconds: 30))}',
                style: TextStyle(
                  color: _failed ? c.danger : c.muted,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
