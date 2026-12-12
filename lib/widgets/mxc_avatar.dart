import 'package:material_ui/material_ui.dart';
import '../desktop/background_pause.dart';
import 'package:matrix/matrix.dart';

import '../desktop/background_pause.dart';
import '../theme/dampchat_theme.dart';
import 'avatar_cache/avatar_disk_cache.dart';
import 'avatar_cache/avatar_image.dart';
import 'avatar_keep_alive.dart';

/// A Matrix avatar (mxc:// URI) with a coloured initial as the fallback.
/// Thumbnails go through authenticated media, so the request carries the
/// access token.
///
/// Decoded avatars are kept in memory (see [AvatarKeepAlive]) so a screen
/// that is rebuilt from scratch, such as the room list after backing out of
/// a room on a phone, shows them on its first frame instead of fetching
/// them again. Small thumbnails are also saved on disk (see
/// [AvatarDiskCache]) so icons are there straight after a cold start.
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

  /// Forgets everything kept for the signed-in account's avatars: the
  /// thumbnail URLs and the files on disk. Call on sign-out.
  static Future<void> forgetAll() {
    _MxcAvatarState._urls.clear();
    return AvatarDiskCache.clear();
  }

  @override
  State<MxcAvatar> createState() => _MxcAvatarState();
}

class _MxcAvatarState extends State<MxcAvatar> {
  // Resolving a thumbnail URL may hit the network once (to check for
  // authenticated media), so remember the result per mxc and size.
  static final _urls = <String, Future<Uri>>{};

  /// `mxc://server/id@px`, or null when there's no avatar.
  String? _key;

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
      _key = null;
      return;
    }
    // Ask for 2x pixels so avatars stay sharp on high-DPI screens.
    final px = (widget.size * 2).round();
    _key = '$mxc@$px';
  }

  Future<Uri> _url(String key) {
    final mxc = widget.mxc!;
    final client = widget.client;
    final px = (widget.size * 2).round();
    return _urls.putIfAbsent(key, () {
      final future = mxc.getThumbnailUri(client, width: px, height: px);
      future.then(
        (_) {},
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

  Widget _image(BuildContext context, String key) {
    // Decode at the size it is drawn at, not the thumbnail's size, so the
    // avatars kept in memory stay small.
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final decodePx = (widget.size * dpr).ceil();
    final client = widget.client;
    final provider = ResizeImage.resizeIfNeeded(
      decodePx,
      null,
      AvatarImage(
        key: key,
        url: () => _url(key),
        httpClient: client.httpClient,
        token: () => client.accessToken,
      ),
    );
    AvatarKeepAlive.hold(
      '$key@$decodePx',
      provider,
      createLocalImageConfiguration(context),
      decodePx * decodePx * 4,
    );
    // Saved on disk: it's a few milliseconds away, so show nothing rather
    // than flash the initial. Otherwise show the initial while it loads.
    final onDisk = AvatarDiskCache.has(key);
    // Animated avatars hold still while the window is in the background.
    return PauseImageInBackground(
      frameBuilder: (context, child, frame, sync) =>
          frame == null && !sync && !onDisk ? _fallback() : child,
      builder: (context, frameBuilder) => Image(
        image: provider,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        frameBuilder: frameBuilder,
        errorBuilder: (_, _, _) => _fallback(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    final child = key == null ? _fallback() : _image(context, key);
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
