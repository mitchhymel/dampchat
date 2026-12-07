import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';

/// A Matrix avatar (mxc:// URI) with a coloured initial as the fallback.
/// Thumbnails go through authenticated media, so the request carries the
/// access token.
class MxcAvatar extends StatefulWidget {
  final Client client;
  final Uri? mxc;
  final String name;
  final double size;

  /// Corner radius; null follows Settings › Appearance › Avatars (a
  /// circle by default).
  final double? radius;

  const MxcAvatar({
    required this.client,
    required this.mxc,
    required this.name,
    this.size = 40,
    this.radius,
    super.key,
  });

  @override
  State<MxcAvatar> createState() => _MxcAvatarState();
}

class _MxcAvatarState extends State<MxcAvatar> {
  // Resolving a thumbnail URL may hit the network once (to check for
  // authenticated media), so remember the result per mxc and size.
  static final _urls = <String, Future<Uri>>{};

  Future<Uri>? _url;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(MxcAvatar old) {
    super.didUpdateWidget(old);
    if (old.mxc != widget.mxc || old.size != widget.size) _resolve();
  }

  void _resolve() {
    final mxc = widget.mxc;
    if (mxc == null || !mxc.isScheme('mxc')) {
      _url = null;
      return;
    }
    // Ask for 2x pixels so avatars stay sharp on high-DPI screens.
    final px = (widget.size * 2).round();
    _url = _urls.putIfAbsent(
      '$mxc@$px',
      () => mxc.getThumbnailUri(widget.client, width: px, height: px),
    );
  }

  Widget _fallback() {
    final name = widget.name.replaceFirst(RegExp(r'^[@#!]'), '');
    return Container(
      color: DampColors.avatarColor(widget.name),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        // Sized to the avatar, not to the text size setting.
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: widget.size * 0.42,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    final child = url == null
        ? _fallback()
        : FutureBuilder<Uri>(
            future: url,
            builder: (context, snap) {
              final uri = snap.data;
              if (uri == null || uri.toString().isEmpty) return _fallback();
              return Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                headers: {
                  'authorization': 'Bearer ${widget.client.accessToken}',
                },
                errorBuilder: (_, _, _) => _fallback(),
              );
            },
          );
    final radius =
        widget.radius ??
        switch (DampStyle.of(context).avatarShape) {
          AvatarShape.circle => null,
          AvatarShape.rounded => widget.size * 0.25,
          AvatarShape.square => widget.size * 0.08,
        };
    return SizedBox.square(
      dimension: widget.size,
      child: radius == null
          ? ClipOval(child: child)
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: child,
            ),
    );
  }
}
