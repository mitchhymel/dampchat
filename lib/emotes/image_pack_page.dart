import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

import '../formatting/formatted_body.dart';
import '../theme/dampchat_theme.dart';
import 'image_packs.dart';
import '../widgets/hover_ink.dart';

/// The custom emoji and sticker packs of a room or space. Packs in a space
/// work in every room of the space.
class ImagePacksPage extends StatefulWidget {
  final Room room;

  const ImagePacksPage({required this.room, super.key});

  @override
  State<ImagePacksPage> createState() => _ImagePacksPageState();
}

class _ImagePacksPageState extends State<ImagePacksPage> {
  StreamSubscription? _sync;

  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    _sync = room.client.onSync.stream.listen((_) {
      if (mounted) setState(() {});
    });
    if (room.partial) {
      room.postLoad().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _sync?.cancel();
    super.dispose();
  }

  Future<void> _newPack() async {
    final name = await _askText(
      context,
      title: 'New pack',
      label: 'Pack name',
      initial: room.isSpace ? '${room.getLocalizedDisplayname()} emoji' : '',
      action: 'Create',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final existing = roomPacks(room).map((p) => p.stateKey).toSet();
    var key = shortcodeFrom(name.trim()).toLowerCase();
    while (existing.contains(key) ||
        room.getState(roomPackType, key)?.content.isNotEmpty == true) {
      key = '${key}_';
    }
    final content = ImagePackContent(
      images: {},
      pack: ImagePackPackContent(displayName: name.trim()),
    );
    try {
      await savePack(room, key, content);
    } catch (e) {
      if (mounted) _snack(context, "Couldn't create the pack: $e");
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ImagePackEditorPage(room: room, stateKey: key, initial: content),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final packs = roomPacks(room);
    final canEdit = canEditPacks(room);
    final noun = room.isSpace ? 'space' : 'room';
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Emoji & stickers'),
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: _newPack,
              icon: const Icon(Icons.add),
              label: const Text('New pack'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              room.isSpace
                  ? 'Packs here can be used by everyone in the space, in '
                        'every room of the space: type :name: in a message '
                        'or pick them as a reaction.'
                  : 'Packs here can be used by everyone in this room: type '
                        ':name: in a message or pick them as a reaction.',
              style: TextStyle(color: c.muted),
            ),
          ),
          if (packs.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                canEdit
                    ? 'This $noun has no packs yet. Create one to add '
                          'custom emoji.'
                    : "This $noun has no packs, and you don't have "
                          'permission to add one.',
                style: TextStyle(color: c.text),
              ),
            ),
          for (final p in packs)
            ListTile(
              leading: SizedBox(
                width: 40,
                height: 40,
                child: p.avatar == null
                    ? Icon(Icons.emoji_emotions_outlined, color: c.muted)
                    : Center(
                        child: InlineMxcImage(
                          client: room.client,
                          mxc: p.avatar!,
                          height: 36,
                          alt: '',
                        ),
                      ),
              ),
              title: Text(p.displayName, style: TextStyle(color: c.text)),
              subtitle: Text(
                '${p.content.images.length} '
                '${p.content.images.length == 1 ? 'image' : 'images'}',
                style: TextStyle(color: c.muted),
              ),
              trailing: Icon(Icons.chevron_right, color: c.muted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ImagePackEditorPage(
                    room: room,
                    stateKey: p.stateKey,
                    initial: p.content,
                  ),
                ),
              ),
            ),
          if (room.encrypted)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pack images are not end-to-end encrypted, even in '
                      'encrypted rooms: the server can see them.',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One pack: its name, what it's for, and its images with their
/// shortcodes. Every change is saved right away.
class ImagePackEditorPage extends StatefulWidget {
  final Room room;
  final String stateKey;
  final ImagePackContent initial;

  const ImagePackEditorPage({
    required this.room,
    required this.stateKey,
    required this.initial,
    super.key,
  });

  @override
  State<ImagePackEditorPage> createState() => _ImagePackEditorPageState();
}

class _ImagePackEditorPageState extends State<ImagePackEditorPage> {
  late final ImagePackContent _pack = _copy(widget.initial);
  bool _busy = false;
  String? _status;

  /// Saves run one after another so quick edits don't overwrite each other.
  Future<void> _queue = Future.value();

  Room get room => widget.room;
  Client get client => room.client;
  bool get canEdit => canEditPacks(room);

  static ImagePackContent _copy(ImagePackContent p) =>
      ImagePackContent.fromJson(p.toJson());

  Future<bool> _save(String what) {
    final snapshot = _copy(_pack);
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      try {
        await savePack(room, widget.stateKey, snapshot);
        done.complete(true);
      } catch (e) {
        if (mounted) _snack(context, "Couldn't $what: $e");
        done.complete(false);
      }
    });
    return done.future;
  }

  Future<void> _rename() async {
    final name = await _askText(
      context,
      title: 'Rename pack',
      label: 'Pack name',
      initial: _pack.pack.displayName ?? '',
      action: 'Save',
    );
    if (name == null || name.trim().isEmpty) return;
    setState(() => _pack.pack.displayName = name.trim());
    await _save('rename the pack');
  }

  bool _usage(ImagePackUsage u) {
    final usage = _pack.pack.usage;
    return usage == null || usage.isEmpty || usage.contains(u);
  }

  Future<void> _toggleUsage(ImagePackUsage u, bool on) async {
    final now = {
      for (final x in ImagePackUsage.values)
        if (x == u ? on : _usage(x)) x,
    };
    if (now.isEmpty) return; // A pack has to be good for something.
    setState(() => _pack.pack.usage = now.toList());
    await _save('change what the pack is for');
  }

  Future<void> _addImages() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(type: FileType.image);
    } catch (e) {
      if (mounted) _snack(context, "Couldn't open the file picker: $e");
      return;
    }
    if (picked.isEmpty) return;
    setState(() => _busy = true);
    var added = 0;
    for (final (i, f) in picked.indexed) {
      setState(() => _status = 'Uploading ${i + 1} of ${picked.length}…');
      try {
        final bytes = await f.readAsBytes();
        final mime = lookupMimeType(f.name, headerBytes: bytes) ?? 'image/png';
        final info = <String, Object?>{'mimetype': mime, 'size': bytes.length};
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          info['w'] = frame.image.width;
          info['h'] = frame.image.height;
          frame.image.dispose();
          codec.dispose();
        } catch (_) {
          // Size is optional.
        }
        final url = await client.uploadContent(
          bytes,
          filename: f.name,
          contentType: mime,
        );
        var code = shortcodeFrom(f.name);
        final base = code;
        var n = 2;
        while (_pack.images.containsKey(code)) {
          code = '${base}_${n++}';
        }
        _pack.images[code] = ImagePackImageContent(url: url, info: info);
        added++;
      } catch (e) {
        if (mounted) _snack(context, "Couldn't upload ${f.name}: $e");
      }
    }
    if (added > 0) await _save('save the new images');
    if (mounted) {
      setState(() {
        _busy = false;
        _status = null;
      });
    }
  }

  Future<void> _editImage(String code) async {
    final image = _pack.images[code];
    if (image == null) return;
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (context) => _ImageDialog(
        client: client,
        image: image,
        shortcode: code,
        taken: _pack.images.keys.where((k) => k != code).toSet(),
      ),
    );
    if (result == null || !mounted) return;
    final (newCode, body) = result;
    if (newCode == code && body == (image.body ?? '')) return;
    image.body = body.isEmpty ? null : body;
    // Keep the order of images when renaming.
    setState(() {
      _pack.images = {
        for (final e in _pack.images.entries)
          if (e.key == code) newCode: image else e.key: e.value,
      };
    });
    await _save('save the image');
  }

  Future<void> _removeImage(String code) async {
    setState(() => _pack.images.remove(code));
    await _save('remove the image');
  }

  Future<void> _deletePack() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete pack?'),
        content: Text(
          'Everyone loses the ${_pack.images.length} emoji in '
          '"${_pack.pack.displayName ?? widget.stateKey}". Messages that '
          'already use them keep showing them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Delete',
              style: TextStyle(color: DampColors.of(context).danger),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await deletePack(room, widget.stateKey);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) _snack(context, "Couldn't delete the pack: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final global = isPackGlobal(client, room.id, widget.stateKey);
    // By shortcode: servers store the pack as canonical JSON (sorted keys),
    // so that's the order everyone else sees too.
    final images = _pack.images.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: Text(_pack.pack.displayName ?? widget.stateKey),
        actions: [
          if (canEdit)
            IconButton(
              tooltip: 'Rename pack',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _rename,
            ),
          if (canEdit)
            IconButton(
              tooltip: 'Delete pack',
              icon: const Icon(Icons.delete_outline),
              onPressed: _deletePack,
            ),
        ],
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : _addImages,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_status ?? 'Add images'),
            )
          : null,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canEdit) ...[
                  CheckboxListTile(
                    value: _usage(ImagePackUsage.emoticon),
                    onChanged: (v) =>
                        _toggleUsage(ImagePackUsage.emoticon, v ?? false),
                    title: const Text('Use as emoji'),
                    subtitle: const Text('In messages and reactions'),
                  ),
                  CheckboxListTile(
                    value: _usage(ImagePackUsage.sticker),
                    onChanged: (v) =>
                        _toggleUsage(ImagePackUsage.sticker, v ?? false),
                    title: const Text('Use as stickers'),
                  ),
                ],
                SwitchListTile(
                  value: global,
                  onChanged: (v) async {
                    try {
                      await setPackGlobal(client, room.id, widget.stateKey, v);
                    } catch (e) {
                      if (context.mounted) {
                        _snack(context, "Couldn't change that: $e");
                      }
                    }
                    if (mounted) setState(() {});
                  },
                  title: const Text('Use in all my rooms'),
                  subtitle: Text(
                    room.isSpace
                        ? 'Just for you. Everyone in the space can already '
                              'use it in the space\'s rooms.'
                        : 'Just for you. Everyone in the room can already '
                              'use it here.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    images.isEmpty
                        ? (canEdit
                              ? 'No images yet. Add some: each gets a '
                                    'shortcode from its file name, which you '
                                    'can change by tapping it.'
                              : 'No images yet.')
                        : '${images.length} '
                              '${images.length == 1 ? 'image' : 'images'}'
                              '${canEdit ? '. Tap one to change its shortcode.' : ''}',
                    style: TextStyle(color: c.muted),
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 120,
                mainAxisExtent: 112,
              ),
              itemCount: images.length,
              itemBuilder: (context, i) {
                final MapEntry(key: code, value: image) = images[i];
                return _ImageTile(
                  client: client,
                  shortcode: code,
                  image: image,
                  onTap: canEdit ? () => _editImage(code) : null,
                  onRemove: canEdit ? () => _removeImage(code) : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageTile extends StatelessWidget {
  final Client client;
  final String shortcode;
  final ImagePackImageContent image;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  const _ImageTile({
    required this.client,
    required this.shortcode,
    required this.image,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Card(
      color: c.sidebar,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: InlineMxcImage(
                          client: client,
                          mxc: image.url,
                          height: 48,
                          alt: shortcode,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      ':$shortcode:',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.text, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            if (onRemove != null)
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  tooltip: 'Remove :$shortcode:',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  color: c.muted,
                  icon: const Icon(Icons.close),
                  onPressed: onRemove,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Edits an image's shortcode and description. Returns (shortcode, body).
class _ImageDialog extends StatefulWidget {
  final Client client;
  final ImagePackImageContent image;
  final String shortcode;
  final Set<String> taken;

  const _ImageDialog({
    required this.client,
    required this.image,
    required this.shortcode,
    required this.taken,
  });

  @override
  State<_ImageDialog> createState() => _ImageDialogState();
}

class _ImageDialogState extends State<_ImageDialog> {
  late final _code = TextEditingController(text: widget.shortcode);
  late final _body = TextEditingController(text: widget.image.body ?? '');

  String? get _error {
    final code = _code.text.trim();
    if (!shortcodePattern.hasMatch(code)) {
      return 'Use 1 to 100 letters, numbers, - or _';
    }
    if (widget.taken.contains(code)) return 'Another image already uses it';
    return null;
  }

  void _submit() {
    if (_error != null) return;
    Navigator.pop(context, (_code.text.trim(), _body.text.trim()));
  }

  @override
  void dispose() {
    _code.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          InlineMxcImage(
            client: widget.client,
            mxc: widget.image.url,
            height: 40,
            alt: '',
          ),
          const SizedBox(width: 12),
          const Text('Edit emoji'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _code,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Shortcode',
              prefixText: ':',
              suffixText: ':',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
              hintText: 'Shown to screen readers',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _error == null ? _submit : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String label,
  required String initial,
  required String action,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(action),
        ),
      ],
    ),
  ).whenComplete(() {
    // Let the dialog finish closing before the controller goes away.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  });
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(text)));
}
