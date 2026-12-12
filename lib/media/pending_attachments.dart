import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';
import 'package:video_player/video_player.dart';

import '../theme/dampchat_theme.dart';
import 'attachment_sender.dart';
import 'media_info.dart';
import 'platform/video_source.dart';
import '../widgets/hover_ink.dart';

/// Videos bigger than this get an icon instead of their first frame, so a
/// huge file doesn't get written to a temp file just for a thumbnail.
const _maxVideoPreviewBytes = 200 * 1024 * 1024;

enum PendingKind { image, video, audio, file }

/// A file waiting above the composer to be sent with the next message.
class PendingAttachment {
  AttachmentSource source;
  final String mimeType;
  final PendingKind kind;

  /// Size in bytes, once known.
  int? size;

  /// The bytes of an image or video, kept for the thumbnail (and so
  /// sending doesn't read the file again).
  Uint8List? bytes;
  VideoPlayerController? video;
  bool failed = false;
  bool _disposed = false;

  PendingAttachment(this.source)
    : mimeType = lookupMimeType(source.name) ?? 'application/octet-stream',
      kind = _kindOf(lookupMimeType(source.name));

  static PendingKind _kindOf(String? mime) {
    if (mime == null) return PendingKind.file;
    if (mime.startsWith('image/')) return PendingKind.image;
    if (mime.startsWith('video/')) return PendingKind.video;
    if (mime.startsWith('audio/')) return PendingKind.audio;
    return PendingKind.file;
  }

  void _dispose() {
    _disposed = true;
    video?.dispose();
    video = null;
  }
}

/// The files attached to the message being written, shown as thumbnails
/// above the composer (like Discord) until Send sends them with the text
/// as their caption, or the user removes them.
class PendingAttachments extends ChangeNotifier {
  /// The server's largest upload, to flag files over it. Asked for the
  /// first time a file is added.
  final Future<int?> Function()? uploadLimit;

  PendingAttachments({this.uploadLimit});

  final List<PendingAttachment> _items = [];
  int? _limit;
  bool _limitAsked = false;

  List<PendingAttachment> get items => List.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;
  int get length => _items.length;

  /// The server's upload limit, once known.
  int? get limit => _limit;

  bool tooBig(PendingAttachment item) {
    final limit = _limit;
    final size = item.size;
    return limit != null && size != null && size > limit;
  }

  /// Why Send can't go yet: a file is over the server's limit, so it would
  /// only fail. Null when everything can be sent.
  String? get cantSendReason {
    final big = _items.where(tooBig).toList();
    if (big.isEmpty) return null;
    final names = big.map((i) => i.source.name).join(', ');
    return '$names ${big.length == 1 ? 'is' : 'are'} bigger than this '
        'server allows (${formatBytes(_limit ?? 0)}). Remove '
        '${big.length == 1 ? 'it' : 'them'} to send.';
  }

  void add(List<AttachmentSource> files) {
    if (files.isEmpty) return;
    for (final f in files) {
      final item = PendingAttachment(f);
      _items.add(item);
      _load(item);
    }
    _loadLimit();
    notifyListeners();
  }

  void remove(PendingAttachment item) {
    if (!_items.remove(item)) return;
    item._dispose();
    notifyListeners();
  }

  /// Hands every file over for sending and empties the list.
  List<AttachmentSource> take() {
    final files = [for (final i in _items) i.source];
    clear();
    return files;
  }

  void clear() {
    if (_items.isEmpty) return;
    for (final i in _items) {
      i._dispose();
    }
    _items.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    for (final i in _items) {
      i._dispose();
    }
    _items.clear();
    super.dispose();
  }

  bool _isDisposed(PendingAttachment item) =>
      item._disposed || !_items.contains(item);

  bool _gone = false;

  /// A thumbnail or size can finish loading after the room closed.
  void _changed() {
    if (!_gone) notifyListeners();
  }

  Future<void> _loadLimit() async {
    if (_limitAsked) return;
    _limitAsked = true;
    try {
      _limit = await uploadLimit?.call();
      if (_limit != null) _changed();
    } catch (e) {
      // Not knowing the limit only means no warning; sending still reports
      // a file that's too big.
      _limitAsked = false;
      Logs().v('Media config unavailable', e);
    }
  }

  /// Reads what the thumbnail needs: the bytes of images and videos, and
  /// the size of anything whose size wasn't known up front.
  Future<void> _load(PendingAttachment item) async {
    final media =
        item.kind == PendingKind.image || item.kind == PendingKind.video;
    try {
      item.size = await item.source.length?.call();
    } catch (e) {
      Logs().v('Size of ${item.source.name} unknown', e);
    }
    if (_isDisposed(item)) return;
    _changed();
    if (!media && item.size != null) return;
    if (item.kind == PendingKind.video &&
        item.size != null &&
        item.size! > _maxVideoPreviewBytes) {
      return;
    }
    try {
      final bytes = await item.source.read();
      if (_isDisposed(item)) return;
      item
        ..size = bytes.length
        ..source = AttachmentSource.bytes(item.source.name, bytes);
      if (media) item.bytes = bytes;
      _changed();
      if (item.kind == PendingKind.video &&
          bytes.length <= _maxVideoPreviewBytes) {
        final controller = await videoControllerFromBytes(
          bytes,
          name: item.source.name,
          mimeType: item.mimeType,
        );
        if (_isDisposed(item)) {
          controller.dispose();
          return;
        }
        await controller.initialize();
        await controller.setVolume(0);
        if (_isDisposed(item)) {
          controller.dispose();
          return;
        }
        item.video = controller;
        _changed();
      }
    } catch (e, s) {
      Logs().w('Preview of ${item.source.name} failed', e, s);
      if (!_isDisposed(item)) {
        item.failed = true;
        _changed();
      }
    }
  }
}

/// The pending files as a row of thumbnails above the composer's text,
/// each with an X to remove it, and a tile to add more.
class PendingAttachmentStrip extends StatelessWidget {
  final PendingAttachments pending;

  /// Picks more files to add. Null hides the add tile.
  final VoidCallback? onAddMore;

  const PendingAttachmentStrip({
    required this.pending,
    this.onAddMore,
    super.key,
  });

  static const tileSize = 112.0;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ListenableBuilder(
      listenable: pending,
      builder: (context, _) {
        if (pending.isEmpty) return const SizedBox.shrink();
        final items = pending.items;
        return Container(
          height: tileSize + 40,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.selected)),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            children: [
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: _Tile(
                    key: ObjectKey(item),
                    item: item,
                    tooBig: pending.tooBig(item),
                    limit: pending.limit,
                    onRemove: () => pending.remove(item),
                  ),
                ),
              if (onAddMore != null)
                Align(
                  alignment: Alignment.topCenter,
                  child: Tooltip(
                    message: 'Add more files',
                    child: InkWell(
                      mouseCursor: clickCursor,
                      borderRadius: BorderRadius.circular(8),
                      onTap: onAddMore,
                      child: Container(
                        width: 56,
                        height: tileSize,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: c.selected, width: 1.5),
                        ),
                        child: Icon(Icons.add, color: c.muted),
                      ),
                    ),
                  ),
                ),
              if (items.length > 1)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Tooltip(
                      message: 'Remove all ${items.length} files',
                      child: InkWell(
                        mouseCursor: clickCursor,
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _removeAll(context),
                        child: Container(
                          width: 72,
                          height: tileSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.selected, width: 1.5),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.delete_sweep_outlined,
                                color: c.danger,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Remove all',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: c.danger, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// Takes every file off the message, with Undo in case it was a slip.
  void _removeAll(BuildContext context) {
    final files = pending.take();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Removed ${files.length} files'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => pending.add(files),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final PendingAttachment item;
  final bool tooBig;
  final int? limit;
  final VoidCallback onRemove;

  const _Tile({
    required this.item,
    required this.tooBig,
    required this.limit,
    required this.onRemove,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    const side = PendingAttachmentStrip.tileSize;
    final video = item.video;
    final Widget thumb;
    if (item.kind == PendingKind.image && item.bytes != null) {
      thumb = Image.memory(
        item.bytes!,
        fit: BoxFit.cover,
        cacheWidth: (side * 2).round(),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _Placeholder(item: item),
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
            child: Icon(Icons.play_circle, color: Colors.white, size: 28),
          ),
        ],
      );
    } else {
      thumb = _Placeholder(item: item);
    }
    final size = item.size;
    final media =
        item.kind == PendingKind.image || item.kind == PendingKind.video;
    // Images and videos are named under the thumbnail; other files have
    // their name on the tile, so the size goes under it.
    final label = tooBig
        ? 'Too big (limit ${formatBytes(limit ?? 0)})'
        : media
        ? item.source.name
        : size == null
        ? ''
        : formatBytes(size);
    return Tooltip(
      message: size == null
          ? item.source.name
          : '${item.source.name} · ${formatBytes(size)}',
      waitDuration: const Duration(milliseconds: 500),
      child: SizedBox(
        width: side,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  width: side,
                  height: side,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: c.sidebar,
                    borderRadius: BorderRadius.circular(8),
                    border: tooBig
                        ? Border.all(color: c.danger, width: 2)
                        : null,
                  ),
                  child: thumb,
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: const CircleBorder(),
                    child: InkWell(
                      mouseCursor: clickCursor,
                      customBorder: const CircleBorder(),
                      onTap: onRemove,
                      child: Tooltip(
                        message: 'Remove ${item.source.name}',
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tooBig ? c.danger : c.muted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final PendingAttachment item;

  const _Placeholder({required this.item});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final icon = switch (item.kind) {
      PendingKind.image => Icons.image_outlined,
      PendingKind.video => Icons.movie_outlined,
      PendingKind.audio => Icons.audiotrack,
      PendingKind.file => Icons.insert_drive_file_outlined,
    };
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: c.muted, size: 32),
          const SizedBox(height: 6),
          Text(
            item.source.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.text, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
