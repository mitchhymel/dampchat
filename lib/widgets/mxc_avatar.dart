import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import 'avatar_keep_alive.dart';

/// A Matrix avatar (mxc:// URI) with a coloured initial as the fallback.
/// Thumbnails go through authenticated media, so the request carries the
/// access token.
///
/// Decoded avatars are kept in memory (see [AvatarKeepAlive]) so a screen
/// that is rebuilt from scratch, such as the room list after backing out of
/// a room on a phone, shows them on its first frame instead of fetching
/// them again.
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

  // The same, for URLs that have already resolved, so a new avatar widget
  // can build the image straight away rather than waiting a frame for a
  // FutureBuilder.
  static final _resolved = <String, Uri>{};

  Future<Uri>? _url;
  Uri? _syncUrl;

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
      _syncUrl = null;
      return;
    }
    // Ask for 2x pixels so avatars stay sharp on high-DPI screens.
    final px = (widget.size * 2).round();
    final key = '$mxc@$px';
    _syncUrl = _resolved[key];
    _url = _urls.putIfAbsent(key, () {
      final future = mxc.getThumbnailUri(widget.client, width: px, height: px);
      future.then(
        (uri) => _resolved[key] = uri,
        onError: (_) {
          // Don't remember failures, so the next avatar can retry.
          _urls.remove(key);
        },
      );
      return future;
    });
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

  Widget _image(BuildContext context, Uri uri) {
    if (uri.toString().isEmpty) return _fallback();
    // Decode at the size it is drawn at, not the thumbnail's size, so the
    // avatars kept in memory stay small.
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final decodePx = (widget.size * dpr).ceil();
    final provider = ResizeImage.resizeIfNeeded(
      decodePx,
      null,
      NetworkImage(
        uri.toString(),
        headers: {'authorization': 'Bearer ${widget.client.accessToken}'},
      ),
    );
    AvatarKeepAlive.hold(
      '$uri@$decodePx',
      provider,
      createLocalImageConfiguration(context),
      decodePx * decodePx * 4,
    );
    return Image(
      image: provider,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => _fallback(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    final syncUrl = _syncUrl;
    final child = syncUrl != null
        ? _image(context, syncUrl)
        : url == null
        ? _fallback()
        : FutureBuilder<Uri>(
            future: url,
            builder: (context, snap) {
              final uri = snap.data;
              if (uri == null) return _fallback();
              return _image(context, uri);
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
