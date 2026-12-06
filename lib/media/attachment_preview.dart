import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';
import 'package:video_player/video_player.dart';

import '../theme/dampchat_theme.dart';
import 'attachment_sender.dart';
import 'media_info.dart';
import 'platform/video_source.dart';

/// What the user chose to send from the attachment preview.
class ConfirmedAttachments {
  final List<AttachmentSource> files;

  /// Sent as the first file's caption. Empty for none.
  final String caption;

  const ConfirmedAttachments(this.files, this.caption);
}

/// Shows the files about to be sent to [roomName], with previews, sizes,
/// a remove button for each, an optional caption and Send / Cancel.
/// Returns null when the user cancels or removes every file.
///
/// [addMore] lets the user pick more files to add to the batch;
/// [uploadLimit] gives the server's largest upload, to flag files over it.
Future<ConfirmedAttachments?> showAttachmentPreview(
  BuildContext context, {
  Future<int?> Function()? uploadLimit,
  required String roomName,
  required List<AttachmentSource> files,
  Future<List<AttachmentSource>> Function()? addMore,
}) => showDialog<ConfirmedAttachments>(
  context: context,
  builder: (_) => _AttachmentPreview(
    uploadLimit: uploadLimit,
    roomName: roomName,
    files: files,
    addMore: addMore,
  ),
);

/// Videos bigger than this get an icon instead of their first frame, so a
/// huge file doesn't get written to a temp file just for a preview.
const _maxVideoPreviewBytes = 200 * 1024 * 1024;

enum _Kind { image, video, audio, file }

class _Item {
  AttachmentSource source;
  final String mimeType;
  final _Kind kind;
  int? size;
  Uint8List? bytes;
  VideoPlayerController? video;
  bool failed = false;
  bool disposed = false;

  _Item(this.source)
    : mimeType = lookupMimeType(source.name) ?? 'application/octet-stream',
      kind = _kindOf(lookupMimeType(source.name));

  static _Kind _kindOf(String? mime) {
    if (mime == null) return _Kind.file;
    if (mime.startsWith('image/')) return _Kind.image;
    if (mime.startsWith('video/')) return _Kind.video;
    if (mime.startsWith('audio/')) return _Kind.audio;
    return _Kind.file;
  }

  void dispose() {
    disposed = true;
    video?.dispose();
    video = null;
  }
}

class _AttachmentPreview extends StatefulWidget {
  final Future<int?> Function()? uploadLimit;
  final String roomName;
  final List<AttachmentSource> files;
  final Future<List<AttachmentSource>> Function()? addMore;

  const _AttachmentPreview({
    this.uploadLimit,
    required this.roomName,
    required this.files,
    this.addMore,
  });

  @override
  State<_AttachmentPreview> createState() => _AttachmentPreviewState();
}

class _AttachmentPreviewState extends State<_AttachmentPreview> {
  final _caption = TextEditingController();
  final List<_Item> _items = [];
  int? _uploadLimit;

  @override
  void initState() {
    super.initState();
    _add(widget.files);
    _loadUploadLimit();
  }

  @override
  void dispose() {
    for (final i in _items) {
      i.dispose();
    }
    _caption.dispose();
    super.dispose();
  }

  Future<void> _loadUploadLimit() async {
    try {
      final limit = await widget.uploadLimit?.call();
      if (mounted) setState(() => _uploadLimit = limit);
    } catch (e) {
      // Not knowing the limit only means no warning; sending still reports
      // a file that's too big.
      Logs().v('Media config unavailable', e);
    }
  }

  void _add(List<AttachmentSource> files) {
    for (final f in files) {
      final item = _Item(f);
      _items.add(item);
      _load(item);
    }
  }

  /// Reads what the preview needs: the bytes of images and videos (kept,
  /// so sending doesn't read them again), and the size of anything whose
  /// size wasn't known up front.
  Future<void> _load(_Item item) async {
    final media = item.kind == _Kind.image || item.kind == _Kind.video;
    try {
      item.size = await item.source.length?.call();
    } catch (e) {
      Logs().v('Size of ${item.source.name} unknown', e);
    }
    if (item.disposed) return;
    if (mounted) setState(() {});
    if (!media && item.size != null) return;
    if (item.kind == _Kind.video &&
        item.size != null &&
        item.size! > _maxVideoPreviewBytes) {
      return;
    }
    try {
      final bytes = await item.source.read();
      if (item.disposed) return;
      item
        ..size = bytes.length
        ..source = AttachmentSource.bytes(item.source.name, bytes);
      if (media) item.bytes = bytes;
      if (mounted) setState(() {});
      if (item.kind == _Kind.video && bytes.length <= _maxVideoPreviewBytes) {
        final controller = await videoControllerFromBytes(
          bytes,
          name: item.source.name,
          mimeType: item.mimeType,
        );
        if (item.disposed) {
          controller.dispose();
          return;
        }
        await controller.initialize();
        await controller.setVolume(0);
        await controller.setLooping(true);
        if (item.disposed) {
          controller.dispose();
          return;
        }
        item.video = controller;
        if (mounted) setState(() {});
      }
    } catch (e, s) {
      Logs().w('Preview of ${item.source.name} failed', e, s);
      if (!item.disposed && mounted) setState(() => item.failed = true);
    }
  }

  void _remove(_Item item) {
    setState(() {
      _items.remove(item);
      item.dispose();
    });
    if (_items.isEmpty) Navigator.of(context).pop();
  }

  Future<void> _addMore() async {
    final more = await widget.addMore?.call();
    if (more == null || more.isEmpty || !mounted) return;
    setState(() => _add(more));
  }

  void _send() {
    if (_items.isEmpty) return;
    Navigator.of(context).pop(
      ConfirmedAttachments([
        for (final i in _items) i.source,
      ], _caption.text.trim()),
    );
  }

  bool _tooBig(_Item i) {
    final limit = _uploadLimit;
    final size = i.size;
    return limit != null && size != null && size > limit;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final screen = MediaQuery.sizeOf(context);
    final narrow = screen.width < 600;
    final single =
        _items.length == 1 &&
        (_items.first.kind == _Kind.image || _items.first.kind == _Kind.video);
    final count = _items.length;
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      _ => false,
    };

    return Dialog(
      backgroundColor: c.sidebar,
      insetPadding: EdgeInsets.symmetric(
        horizontal: narrow ? 12 : 40,
        vertical: 24,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      count == 1
                          ? 'Send to ${widget.roomName}'
                          : 'Send $count files to ${widget.roomName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    icon: Icon(Icons.close, color: c.muted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: single
                  ? _BigPreview(
                      item: _items.first,
                      tooBig: _tooBig(_items.first),
                      limit: _uploadLimit,
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: count,
                      itemBuilder: (context, i) => _ItemTile(
                        item: _items[i],
                        tooBig: _tooBig(_items[i]),
                        limit: _uploadLimit,
                        onRemove: () => _remove(_items[i]),
                      ),
                    ),
            ),
            if (widget.addMore != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _addMore,
                    icon: const Icon(Icons.add),
                    label: const Text('Add more'),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: TextField(
                controller: _caption,
                autofocus: desktop || kIsWeb,
                textInputAction: TextInputAction.send,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _send(),
                style: TextStyle(color: c.text),
                decoration: InputDecoration(
                  hintText: 'Add a caption (optional)',
                  hintStyle: TextStyle(color: c.muted),
                  filled: true,
                  fillColor: c.input,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: count == 0 ? null : _send,
                    icon: const Icon(Icons.send, size: 18),
                    label: Text(count > 1 ? 'Send $count' : 'Send'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _details(_Item i) {
  final size = i.size;
  final type = switch (i.kind) {
    _Kind.image => 'Image',
    _Kind.video => 'Video',
    _Kind.audio => 'Audio',
    _Kind.file => 'File',
  };
  return size == null ? type : '$type · ${formatBytes(size)}';
}

class _TooBigNote extends StatelessWidget {
  final int? limit;

  const _TooBigNote({required this.limit});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Text(
      'Too big for this server (limit ${formatBytes(limit ?? 0)})',
      style: TextStyle(color: c.danger, fontSize: 12),
    );
  }
}

/// One image or video on its own: shown large, a video plays on tap.
class _BigPreview extends StatefulWidget {
  final _Item item;
  final bool tooBig;
  final int? limit;

  const _BigPreview({
    required this.item,
    required this.tooBig,
    required this.limit,
  });

  @override
  State<_BigPreview> createState() => _BigPreviewState();
}

class _BigPreviewState extends State<_BigPreview> {
  Future<void> _togglePlay() async {
    final v = widget.item.video;
    if (v == null) return;
    if (v.value.isPlaying) {
      await v.pause();
    } else {
      await v.play();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final item = widget.item;
    final maxH = MediaQuery.sizeOf(context).height * 0.5;
    final video = item.video;
    final Widget preview;
    if (item.kind == _Kind.image && item.bytes != null) {
      preview = Image.memory(
        item.bytes!,
        fit: BoxFit.contain,
        cacheWidth: 1200,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _Placeholder(item: item, size: 96),
      );
    } else if (video != null) {
      preview = GestureDetector(
        onTap: _togglePlay,
        child: AspectRatio(
          aspectRatio: video.value.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(video),
              if (!video.value.isPlaying)
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      color: Colors.white,
                      size: 36,
                      semanticLabel: 'Play',
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    } else if (item.failed ||
        (item.kind == _Kind.video &&
            (item.size ?? 0) > _maxVideoPreviewBytes)) {
      preview = _Placeholder(item: item, size: 96);
    } else {
      preview = const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH, minHeight: 120),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: Colors.black,
                child: Center(child: preview),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            item.source.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.text, fontWeight: FontWeight.w500),
          ),
          Text(_details(item), style: TextStyle(color: c.muted, fontSize: 12)),
          if (widget.tooBig) _TooBigNote(limit: widget.limit),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// A row in the list of several files: thumbnail, name, size, remove.
class _ItemTile extends StatelessWidget {
  final _Item item;
  final bool tooBig;
  final int? limit;
  final VoidCallback onRemove;

  const _ItemTile({
    required this.item,
    required this.tooBig,
    required this.limit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    const side = 56.0;
    final video = item.video;
    Widget thumb;
    if (item.kind == _Kind.image && item.bytes != null) {
      thumb = Image.memory(
        item.bytes!,
        fit: BoxFit.cover,
        cacheWidth: 168,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _Placeholder(item: item, size: 28),
      );
    } else if (video != null) {
      thumb = Stack(
        fit: StackFit.expand,
        children: [
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: video.value.size.width,
              height: video.value.size.height,
              child: VideoPlayer(video),
            ),
          ),
          const Center(
            child: Icon(Icons.play_circle, color: Colors.white, size: 24),
          ),
        ],
      );
    } else {
      thumb = _Placeholder(item: item, size: 28);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: side,
              height: side,
              child: ColoredBox(color: c.input, child: thumb),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.source.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.text, fontWeight: FontWeight.w500),
                ),
                Text(
                  _details(item),
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
                if (tooBig) _TooBigNote(limit: limit),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove ${item.source.name}',
            icon: Icon(Icons.close, color: c.muted),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final _Item item;
  final double size;

  const _Placeholder({required this.item, required this.size});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final icon = switch (item.kind) {
      _Kind.image => Icons.image_outlined,
      _Kind.video => Icons.movie_outlined,
      _Kind.audio => Icons.audiotrack,
      _Kind.file => Icons.insert_drive_file_outlined,
    };
    return Center(
      child: Icon(icon, color: c.muted, size: size),
    );
  }
}
