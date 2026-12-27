import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:video_player/video_player.dart';

import '../desktop/background_pause.dart';
import '../diagnostics/app_log.dart';
import '../diagnostics/media_activity.dart';
import '../formatting/formatted_body.dart';
import '../settings/media_settings.dart';
import '../theme/dampchat_theme.dart';
import 'audio_player.dart';
import 'gif_player.dart';
import 'media_cache.dart';
import 'media_info.dart';
import 'media_pager_page.dart';
import 'platform/video_source.dart';
import 'save_attachment.dart';
import 'upload_progress.dart';
import 'video_player_page.dart';
import '../widgets/hover_ink.dart';

/// Largest box an image or video preview takes up in the message list.
const maxPreviewWidth = 400.0;
const maxPreviewHeight = 320.0;

/// Videos without a thumbnail are previewed by loading the video itself and
/// showing its first frame, but only when they're small enough that doing so
/// for every one on screen is cheap.
const _maxFirstFramePreviewBytes = 25 * 1024 * 1024;

/// Whether [event] is a message this file renders (image, sticker, video,
/// audio or generic file) rather than text.
bool isMediaEvent(Event event) {
  if (event.type == EventTypes.Sticker) return true;
  if (event.type != EventTypes.Message) return false;
  return const {
    MessageTypes.Image,
    MessageTypes.Video,
    MessageTypes.Audio,
    MessageTypes.File,
  }.contains(event.messageType);
}

/// The body of an attachment message: an inline image or GIF, a video
/// preview, an audio player, or a file card. Encrypted attachments are decrypted by the SDK.
class MessageMedia extends StatelessWidget {
  final Event event;

  /// Wraps the caption (not the media), e.g. in a card in Cards style.
  final Widget Function(Widget caption)? wrapCaption;

  /// Lines the caption and media up on the right (the user's own messages
  /// in Cards style).
  final bool alignEnd;

  /// Whether the caption's text can be selected with the mouse.
  final bool selectable;

  const MessageMedia({
    required this.event,
    this.wrapCaption,
    this.alignEnd = false,
    this.selectable = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final caption = event.mediaCaption;
    final Widget media = switch (event.messageType) {
      _ when event.type == EventTypes.Sticker => _ImagePreview(
        event: event,
        maxW: 160,
        maxH: 160,
      ),
      MessageTypes.Image => _ImagePreview(event: event),
      MessageTypes.Video => _VideoPreview(event: event),
      MessageTypes.Audio => AudioMessage(event: event),
      _ => _FileCard(event: event),
    };
    final upload = event.status.isSending
        ? UploadProgress.of(event.eventId)
        : null;
    if (caption == null && upload == null) return media;
    Widget? captionText;
    if (caption != null) {
      // A formatted caption (bold, links, mentions, custom emoji) renders
      // like any message; a plain one as its text.
      captionText = isHtmlCaption(event)
          ? FormattedBody(event: event, selectable: selectable)
          : selectable
          ? SelectableText(
              caption,
              style: TextStyle(color: c.text, fontSize: 15, height: 1.35),
            )
          : Text(
              caption,
              style: TextStyle(color: c.text, fontSize: 15, height: 1.35),
            );
      captionText = wrapCaption?.call(captionText) ?? captionText;
    }
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (captionText != null) ...[captionText, const SizedBox(height: 4)],
        media,
        if (upload != null) UploadProgressBar(event: event, progress: upload),
      ],
    );
  }
}

/// Under an attachment that's still being sent: how much of it has been
/// uploaded, or what the app is doing before the upload starts.
class UploadProgressBar extends StatelessWidget {
  final Event event;
  final ValueListenable<UploadState> progress;

  const UploadProgressBar({
    required this.event,
    required this.progress,
    super.key,
  });

  String _label(UploadState s) {
    if (s.cancelling) return 'Cancelling…';
    if (!s.started) {
      return switch (event.fileSendingStatus) {
        FileSendingStatus.encrypting => 'Encrypting…',
        _ => 'Preparing…',
      };
    }
    if (s.sent >= s.total) return 'Sending…';
    final percent = (s.fraction! * 100).floor();
    return 'Uploading $percent% · ${formatBytes(s.sent)} of '
        '${formatBytes(s.total)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxPreviewWidth),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ValueListenableBuilder(
          valueListenable: progress,
          builder: (context, s, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: s.fraction,
                  minHeight: 4,
                  color: c.accent,
                  backgroundColor: c.input,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _label(s),
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                  ),
                  // Too late once the file is up: only the message is left.
                  if (!s.cancelling && !s.uploaded)
                    TextButton.icon(
                      key: const ValueKey('cancel-upload'),
                      onPressed: () => UploadProgress.cancel(event.eventId),
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text('Cancel'),
                      style: TextButton.styleFrom(
                        foregroundColor: c.muted,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 12),
                      ),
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

/// Fits a preview of [aspect] (width / height) inside the max preview box.
Size previewSize(
  double? aspect, {
  double maxW = maxPreviewWidth,
  double maxH = maxPreviewHeight,
}) {
  final a = aspect ?? 4 / 3;
  var w = maxW;
  var h = w / a;
  if (h > maxH) {
    h = maxH;
    w = h * a;
  }
  // Keep very tall or very wide images clickable.
  return Size(w.clamp(64, maxW), h.clamp(48, maxH));
}

/// Rounded, clickable box that previews sit in.
class PreviewFrame extends StatelessWidget {
  final Size size;
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  const PreviewFrame({
    required this.size,
    required this.child,
    this.onTap,
    this.semanticLabel,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Shrink, keeping the aspect ratio, when the chat column is narrower
        // than the preview (phones).
        final scale = constraints.maxWidth < size.width
            ? constraints.maxWidth / size.width
            : 1.0;
        return _frame(c, size * scale);
      },
    );
  }

  Widget _frame(DampColors c, Size size) {
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: MouseRegion(
        cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: size.width,
            height: size.height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.input,
              borderRadius: BorderRadius.circular(8),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ImagePreview extends StatefulWidget {
  final Event event;
  final double maxW;
  final double maxH;

  const _ImagePreview({
    required this.event,
    this.maxW = maxPreviewWidth,
    this.maxH = maxPreviewHeight,
  });

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  late Future<MatrixFile> _file;

  /// This picture's own [Hero] tag, so the viewer grows out of it (the
  /// same message can be on screen twice, say in a thread panel).
  final _heroTag = Object();

  /// The bytes on show, handed to the viewer to show at once.
  Uint8List? _shown;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_ImagePreview old) {
    super.didUpdateWidget(old);
    if (old.event.eventId != widget.event.eventId) _load();
  }

  void _load() {
    final e = widget.event;
    // Thumbnails of GIFs are usually a still frame, so animate the original.
    final thumb = e.hasThumbnail && !e.isGif;
    _file = MediaCache.loadImage(e, thumbnail: thumb);
  }

  void _retry() => setState(_load);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final e = widget.event;
    final size = previewSize(
      e.mediaAspectRatio,
      maxW: widget.maxW,
      maxH: widget.maxH,
    );
    return PreviewFrame(
      size: size,
      semanticLabel: e.mediaFileName,
      onTap: e.type == EventTypes.Sticker || e.isGif
          ? null
          : () => MediaPagerPage.openFromChat(
              context,
              e,
              heroTag: _heroTag,
              placeholder: _shown,
            ),
      child: FutureBuilder<MatrixFile>(
        future: _file,
        builder: (context, snap) {
          if (snap.hasError) {
            logImageFailure(e, 'download', snap.error);
            return MediaErrorTile(
              message: "Couldn't load image",
              onRetry: _retry,
            );
          }
          final file = snap.data;
          if (file == null) {
            return Center(
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: c.muted,
                ),
              ),
            );
          }
          if (e.isGif) {
            // Tap plays or pauses; the corner button opens the viewer.
            return ValueListenableBuilder<MediaPrefs>(
              valueListenable: MediaPrefs.listenable(e.room.client),
              builder: (context, prefs, _) => Stack(
                fit: StackFit.expand,
                children: [
                  GifPlayer(
                    bytes: file.bytes,
                    autoplay: prefs.autoplayGifs,
                    fit: e.type == EventTypes.Sticker
                        ? BoxFit.contain
                        : BoxFit.cover,
                    errorBuilder: (_) {
                      logImageFailure(e, 'decode', null, file.bytes);
                      return const MediaErrorTile(
                        message: "Can't show this image",
                      );
                    },
                  ),
                  const Positioned(
                    left: 6,
                    bottom: 6,
                    child: MediaBadge('GIF'),
                  ),
                  if (e.type != EventTypes.Sticker)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: GifCornerButton(
                        tooltip: 'Open',
                        icon: Icons.open_in_full_rounded,
                        onPressed: () =>
                            MediaPagerPage.openFromChat(context, e),
                      ),
                    ),
                ],
              ),
            );
          }
          _shown = file.bytes;
          // Animated stickers hold still while the window is in the
          // background.
          final image = PauseImageInBackground(
            builder: (context, frameBuilder) => Image.memory(
              file.bytes,
              fit: e.type == EventTypes.Sticker ? BoxFit.contain : BoxFit.cover,
              gaplessPlayback: true,
              frameBuilder: frameBuilder,
              errorBuilder: (_, error, _) {
                logImageFailure(e, 'decode', error, file.bytes);
                return const MediaErrorTile(message: "Can't show this image");
              },
            ),
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              if (e.type == EventTypes.Sticker)
                image
              else
                Hero(tag: _heroTag, child: image),
            ],
          );
        },
      ),
    );
  }
}

class _VideoPreview extends StatefulWidget {
  final Event event;

  const _VideoPreview({required this.event});

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  Future<MatrixFile>? _thumb;
  VideoPlayerController? _firstFrame;
  bool _firstFrameFailed = false;
  final _activity = MediaActivityToken(ActiveMediaKind.videoPreview);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_VideoPreview old) {
    super.didUpdateWidget(old);
    if (old.event.eventId != widget.event.eventId) {
      _disposeFirstFrame();
      _load();
    }
  }

  void _load() {
    final e = widget.event;
    if (e.hasThumbnail) {
      _thumb = MediaCache.loadImage(e, thumbnail: true);
      return;
    }
    _thumb = null;
    final size = e.mediaSize;
    if (size == null || size <= _maxFirstFramePreviewBytes) {
      _loadFirstFrame();
    }
  }

  /// No thumbnail was sent, so load the video and show its first frame.
  Future<void> _loadFirstFrame() async {
    final e = widget.event;
    try {
      final file = await MediaCache.load(e);
      if (!mounted || widget.event.eventId != e.eventId) return;
      final controller = await videoControllerFromBytes(
        file.bytes,
        name: file.name,
        mimeType: file.mimeType,
      );
      if (!mounted || widget.event.eventId != e.eventId) {
        controller.dispose();
        return;
      }
      await controller.initialize();
      await controller.setVolume(0);
      if (!mounted || widget.event.eventId != e.eventId) {
        controller.dispose();
        return;
      }
      setState(() => _firstFrame = controller);
      _activity.active = true;
    } catch (err) {
      Logs().w('Video preview failed', err);
      if (mounted) setState(() => _firstFrameFailed = true);
    }
  }

  void _disposeFirstFrame() {
    _firstFrame?.dispose();
    _firstFrame = null;
    _firstFrameFailed = false;
    _activity.active = false;
  }

  @override
  void dispose() {
    _disposeFirstFrame();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final controller = _firstFrame;
    final aspect =
        e.mediaAspectRatio ??
        (controller != null && controller.value.isInitialized
            ? controller.value.aspectRatio
            : 16 / 9);
    final duration = e.mediaDuration ?? controller?.value.duration;

    Widget background;
    if (_thumb != null) {
      background = FutureBuilder<MatrixFile>(
        future: _thumb,
        builder: (context, snap) => snap.data == null
            ? const SizedBox.shrink()
            : Image.memory(
                snap.data!.bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
      );
    } else if (controller != null) {
      background = FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      );
    } else {
      background = const ColoredBox(color: Colors.black);
    }

    return PreviewFrame(
      size: previewSize(aspect),
      semanticLabel: 'Play video ${e.mediaFileName}',
      onTap: () => VideoPlayerPage.open(context, e),
      child: Stack(
        fit: StackFit.expand,
        children: [
          background,
          Center(
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 34,
              ),
            ),
          ),
          if (duration != null && duration > Duration.zero)
            Positioned(
              right: 6,
              bottom: 6,
              child: MediaBadge(formatDuration(duration)),
            ),
          if (_thumb == null && controller == null && !_firstFrameFailed)
            const Positioned(
              left: 8,
              bottom: 8,
              child: SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white54,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A non-media attachment: icon, name, size and a download button.
class _FileCard extends StatefulWidget {
  final Event event;

  const _FileCard({required this.event});

  @override
  State<_FileCard> createState() => _FileCardState();
}

class _FileCardState extends State<_FileCard> {
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await saveAttachment(context, widget.event);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final e = widget.event;
    final size = e.mediaSize;
    const icon = Icons.insert_drive_file_outlined;
    return Container(
      constraints: const BoxConstraints(maxWidth: maxPreviewWidth),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: c.sidebar,
        border: Border.all(color: c.divider),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 34, color: c.accent),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  e.mediaFileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
                ),
                if (size != null)
                  Text(
                    formatBytes(size),
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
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

class MediaBadge extends StatelessWidget {
  final String text;

  const MediaBadge(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class MediaErrorTile extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const MediaErrorTile({required this.message, this.onRetry, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return InkWell(
      mouseCursor: clickCursor,
      onTap: onRetry,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined, color: c.muted),
              const SizedBox(height: 4),
              Text(
                onRetry == null ? message : '$message. Tap to retry.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small round button over a GIF's corner (open in viewer, open link).
class GifCornerButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  const GifCornerButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Events whose image failure is already in the log, so rebuilds don't
/// repeat it.
final _loggedImageFailures = <String>{};

/// Notes in the diagnostics log that an image message couldn't be shown,
/// with what helps tell why (type, extension, size, first bytes) and
/// nothing about who sent it or what it shows.
@visibleForTesting
void logImageFailure(
  Event e,
  String stage,
  Object? error, [
  Uint8List? bytes,
]) {
  if (!_loggedImageFailures.add('${e.eventId}/$stage')) return;
  final name = e.mediaFileName;
  final dot = name.lastIndexOf('.');
  final ext = dot >= 0 && name.length - dot <= 6
      ? name.substring(dot).toLowerCase()
      : 'none';
  final head = bytes == null
      ? ''
      : ', starts ${bytes.take(12).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}'
            ' (${bytes.length} bytes)';
  AppLog.instance.warn(
    'Image not shown ($stage): type ${e.attachmentMimetype.isEmpty ? 'unknown' : e.attachmentMimetype}, '
    'extension $ext, encrypted ${e.isAttachmentEncrypted}, '
    'thumbnail ${e.hasThumbnail}$head',
    error,
  );
}
