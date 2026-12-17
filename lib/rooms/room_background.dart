import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

import '../desktop/background_pause.dart';
import '../theme/color_picker.dart';
import '../theme/dampchat_theme.dart';

/// Account data type for chat backgrounds. The Matrix spec has no room
/// background or wallpaper event, so this is our own type: in global
/// account data it's the default for every room, in a room's account data
/// it's that room's own. Account data belongs to the user, so only they see
/// it, and it syncs to all their signed-in devices.
///
/// Content: `{"color": "#RRGGBB"}` or `{"image": "mxc://…", "dim": 0.4,
/// "blur": 0}`. `{}` means none (a room then uses the default).
const chatBackgroundType = 'com.dampchat.chat_background';

@immutable
class ChatBackground {
  final Color? color;
  final Uri? image;

  /// How much of the chat background colour is laid over [image], 0 to
  /// 0.9, so messages stay readable.
  final double dim;

  /// Blur radius applied to [image].
  final double blur;

  const ChatBackground({this.color, this.image, this.dim = 0.4, this.blur = 0});

  static const none = ChatBackground();

  bool get isNone => color == null && image == null;

  static ChatBackground fromJson(Object? json) {
    if (json is! Map) return none;
    final image = json['image'];
    final uri = image is String ? Uri.tryParse(image) : null;
    if (uri != null && uri.isScheme('mxc')) {
      final dim = json['dim'], blur = json['blur'];
      return ChatBackground(
        image: uri,
        dim: dim is num ? dim.toDouble().clamp(0, 0.9) : 0.4,
        blur: blur is num ? blur.toDouble().clamp(0, 30) : 0,
      );
    }
    final color = json['color'];
    final parsed = color is String ? parseHexColor(color) : null;
    return parsed == null ? none : ChatBackground(color: parsed);
  }

  Map<String, Object?> toJson() {
    final image = this.image;
    if (image != null) {
      return {'image': image.toString(), 'dim': dim, 'blur': blur};
    }
    final color = this.color;
    if (color != null) return {'color': colorToHex(color)};
    return {};
  }

  /// The room's own background, if it has one.
  static ChatBackground ofRoom(Room room) =>
      fromJson(room.roomAccountData[chatBackgroundType]?.content);

  /// The default background for rooms without their own.
  static ChatBackground ofClient(Client client) =>
      fromJson(client.accountData[chatBackgroundType]?.content);

  /// What [room] shows: its own background, else the default.
  static ChatBackground effective(Room room) {
    final own = ofRoom(room);
    return own.isNone ? ofClient(room.client) : own;
  }

  /// Saves [bg] as [room]'s background, or the default when [room] is null.
  static Future<void> save(Client client, Room? room, ChatBackground bg) {
    final userId = client.userID!;
    return room == null
        ? client.setAccountData(userId, chatBackgroundType, bg.toJson())
        : client.setAccountDataPerRoom(
            userId,
            room.id,
            chatBackgroundType,
            bg.toJson(),
          );
  }

  @override
  bool operator ==(Object other) =>
      other is ChatBackground &&
      other.color == color &&
      other.image == image &&
      other.dim == dim &&
      other.blur == blur;

  @override
  int get hashCode => Object.hash(color, image, dim, blur);
}

/// Background image files, downloaded once per run.
class _ImageCache {
  static final _bytes = <String, Future<Uint8List>>{};

  static Future<Uint8List> load(Client client, Uri mxc) =>
      _bytes.putIfAbsent(mxc.toString(), () async {
        try {
          final res = await client.getContent(mxc.host, mxc.pathSegments.last);
          return res.data;
        } catch (e) {
          _bytes.remove(mxc.toString());
          rethrow;
        }
      });

  static void put(Uri mxc, Uint8List bytes) =>
      _bytes[mxc.toString()] = Future.value(bytes);
}

/// Whether [sync] changed anyone's chat background.
bool _touchesBackground(SyncUpdate sync) {
  if (sync.accountData?.any((e) => e.type == chatBackgroundType) ?? false) {
    return true;
  }
  return sync.rooms?.join?.values.any(
        (r) => r.accountData?.any((e) => e.type == chatBackgroundType) ?? false,
      ) ??
      false;
}

/// Paints [room]'s background (its own, else the default), following
/// changes from any device. Fills its parent; put it under the timeline.
class RoomBackground extends StatefulWidget {
  final Room room;

  const RoomBackground({required this.room, super.key});

  @override
  State<RoomBackground> createState() => _RoomBackgroundState();
}

class _RoomBackgroundState extends State<RoomBackground> {
  late StreamSubscription<SyncUpdate> _sub;
  late ChatBackground _bg = ChatBackground.effective(widget.room);

  @override
  void initState() {
    super.initState();
    _sub = widget.room.client.onSync.stream
        .where(_touchesBackground)
        .listen((_) => _refresh());
  }

  @override
  void didUpdateWidget(RoomBackground old) {
    super.didUpdateWidget(old);
    if (old.room.id != widget.room.id) _refresh();
  }

  void _refresh() {
    final now = ChatBackground.effective(widget.room);
    if (now != _bg && mounted) setState(() => _bg = now);
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ChatBackgroundView(client: widget.room.client, background: _bg);
}

/// Draws [background] over the theme's chat colour.
class ChatBackgroundView extends StatelessWidget {
  final Client client;
  final ChatBackground background;
  final Widget? child;

  const ChatBackgroundView({
    required this.client,
    required this.background,
    this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final image = background.image;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: background.color ?? c.chat),
        if (image != null)
          FutureBuilder<Uint8List>(
            future: _ImageCache.load(client, image),
            builder: (context, snap) {
              final bytes = snap.data;
              if (bytes == null) return const SizedBox.shrink();
              Widget img = PauseImageInBackground(
                followsGifPlayback: false,
                builder: (context, frameBuilder) => Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  frameBuilder: frameBuilder,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              );
              if (background.blur > 0) {
                img = ClipRect(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: background.blur,
                      sigmaY: background.blur,
                      tileMode: TileMode.decal,
                    ),
                    child: img,
                  ),
                );
              }
              return img;
            },
          ),
        if (image != null && background.dim > 0)
          ColoredBox(color: c.chat.withValues(alpha: background.dim)),
        ?child,
      ],
    );
  }
}

/// Picks a room's background (or the default one when [room] is null):
/// none, a colour, or an image with dim and blur.
class ChatBackgroundPage extends StatefulWidget {
  final Client client;
  final Room? room;

  const ChatBackgroundPage({required this.client, this.room, super.key});

  @override
  State<ChatBackgroundPage> createState() => _ChatBackgroundPageState();
}

enum _Kind { none, color, image }

class _ChatBackgroundPageState extends State<ChatBackgroundPage> {
  late ChatBackground _saved = _current();
  late ChatBackground _bg = _saved;
  late _Kind _kind = _kindOf(_bg);
  Color _color = const Color(0xFF203040);
  Uri? _image;
  double _dim = 0.4;
  double _blur = 0;
  bool _busy = false;

  ChatBackground _current() => widget.room == null
      ? ChatBackground.ofClient(widget.client)
      : ChatBackground.ofRoom(widget.room!);

  static _Kind _kindOf(ChatBackground bg) => bg.image != null
      ? _Kind.image
      : bg.color != null
      ? _Kind.color
      : _Kind.none;

  @override
  void initState() {
    super.initState();
    _color = _bg.color ?? _color;
    _image = _bg.image;
    _dim = _bg.image != null ? _bg.dim : 0.4;
    _blur = _bg.blur;
  }

  ChatBackground get _draft => switch (_kind) {
    _Kind.none => ChatBackground.none,
    _Kind.color => ChatBackground(color: _color),
    _Kind.image =>
      _image == null
          ? ChatBackground.none
          : ChatBackground(image: _image, dim: _dim, blur: _blur),
  };

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickImage() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(type: FileType.image);
    } catch (e) {
      _snack("Couldn't open the file picker: $e");
      return;
    }
    if (picked.isEmpty) return;
    final f = picked.first;
    setState(() => _busy = true);
    try {
      final bytes = await f.readAsBytes();
      final mime = lookupMimeType(f.name, headerBytes: bytes) ?? 'image/jpeg';
      final url = await widget.client.uploadContent(
        bytes,
        filename: f.name,
        contentType: mime,
      );
      _ImageCache.put(url, bytes);
      if (mounted) {
        setState(() {
          _image = url;
          _kind = _Kind.image;
        });
      }
    } catch (e) {
      _snack("Couldn't upload ${f.name}: $e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final draft = _draft;
      await ChatBackground.save(widget.client, widget.room, draft);
      _saved = draft;
      _bg = draft;
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      _snack("Couldn't save the background: $e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final room = widget.room;
    final draft = _draft;
    final changed = draft != _saved;
    // What the preview shows: a room with no background of its own
    // falls back to the default.
    final shown = room != null && draft.isNone
        ? ChatBackground.ofClient(widget.client)
        : draft;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: Text(
          room == null
              ? 'Default chat background'
              : 'Background for ${room.getLocalizedDisplayname()}',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: changed && !_busy ? _save : null,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                foregroundDecoration: BoxDecoration(
                  border: Border.all(color: c.divider),
                  borderRadius: BorderRadius.circular(
                    DampStyle.of(context).scaled(12),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    DampStyle.of(context).scaled(12),
                  ),
                ),
                child: SizedBox(
                  height: 220,
                  child: ChatBackgroundView(
                    client: widget.client,
                    background: shown,
                    child: const _PreviewMessages(),
                  ),
                ),
              ),
              if (_busy) const LinearProgressIndicator(),
              const SizedBox(height: 16),
              SegmentedButton<_Kind>(
                segments: [
                  ButtonSegment(
                    value: _Kind.none,
                    label: Text(room == null ? 'Theme color' : 'Default'),
                    icon: const Icon(Icons.format_color_reset_outlined),
                  ),
                  const ButtonSegment(
                    value: _Kind.color,
                    label: Text('Color'),
                    icon: Icon(Icons.palette_outlined),
                  ),
                  const ButtonSegment(
                    value: _Kind.image,
                    label: Text('Image'),
                    icon: Icon(Icons.image_outlined),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (s) {
                  setState(() => _kind = s.first);
                  if (s.first == _Kind.image && _image == null) _pickImage();
                },
              ),
              const SizedBox(height: 8),
              if (_kind == _Kind.none)
                _Note(
                  room == null
                      ? 'Rooms use the theme’s chat background color.'
                      : 'This room uses the default background from '
                            'Settings › Appearance.',
                ),
              if (_kind == _Kind.color)
                ListTile(
                  leading: _Swatch(_color),
                  title: const Text('Background color'),
                  subtitle: Text(colorToHex(_color)),
                  onTap: () async {
                    final picked = await pickColor(
                      context,
                      initial: _color,
                      title: 'Background color',
                      contrastWith: c.text,
                      contrastLabel: 'Contrast with text',
                      isBackground: true,
                    );
                    if (picked != null) setState(() => _color = picked);
                  },
                ),
              if (_kind == _Kind.image) ...[
                ListTile(
                  leading: const Icon(Icons.upload_file),
                  title: Text(
                    _image == null ? 'Choose an image' : 'Choose another image',
                  ),
                  onTap: _busy ? null : _pickImage,
                ),
                _SliderTile(
                  label: 'Dim',
                  help:
                      'Fades the image into the chat color so messages '
                      'stay readable.',
                  value: _dim,
                  max: 0.9,
                  display: '${(_dim * 100).round()}%',
                  onChanged: (v) => setState(() => _dim = v),
                ),
                _SliderTile(
                  label: 'Blur',
                  value: _blur,
                  max: 30,
                  display: _blur == 0 ? 'Off' : _blur.round().toString(),
                  onChanged: (v) => setState(() => _blur = v.roundToDouble()),
                ),
                const _Note(
                  'The image is uploaded to your homeserver unencrypted, '
                  'like an avatar.',
                ),
              ],
              const SizedBox(height: 8),
              _Note(
                'Only you see this background. It’s saved to your Matrix '
                'account, so it follows you to your other devices '
                '(dampchat only: the Matrix spec has no shared room '
                'background).',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewMessages extends StatelessWidget {
  const _PreviewMessages();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final r = DampStyle.of(context).scaled(10);
    Widget bubble(String text, {bool own = false}) => Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: own ? c.accent : c.card,
          borderRadius: BorderRadius.circular(r),
        ),
        child: Text(text, style: TextStyle(color: own ? c.onAccent : c.text)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'How messages look on it',
              style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
            ),
          ),
          bubble('Looks good from here!'),
          bubble('Nice background 🌧️', own: true),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;

  const _Swatch(this.color);

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: DampColors.of(context).muted),
    ),
  );
}

class _SliderTile extends StatelessWidget {
  final String label;
  final String? help;
  final double value;
  final double max;
  final String display;
  final ValueChanged<double> onChanged;

  const _SliderTile({
    required this.label,
    required this.value,
    required this.max,
    required this.display,
    required this.onChanged,
    this.help,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(display, style: TextStyle(color: c.muted)),
            ],
          ),
          if (help != null)
            Text(help!, style: TextStyle(color: c.muted, fontSize: 12)),
          Slider(value: value.clamp(0, max), max: max, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;

  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Text(
      text,
      style: TextStyle(color: DampColors.of(context).muted, fontSize: 13),
    ),
  );
}
