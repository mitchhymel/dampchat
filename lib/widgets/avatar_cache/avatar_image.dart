import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'avatar_disk_cache.dart';

/// An avatar thumbnail, read from [AvatarDiskCache] when it's there and
/// otherwise downloaded (with the access token, for authenticated media)
/// and saved there for next time.
///
/// Two of these are equal when their [key] is, so the image cache and
/// [AvatarKeepAlive] share one decoded image per mxc and size.
@immutable
class AvatarImage extends ImageProvider<AvatarImage> {
  /// The mxc:// URI and requested thumbnail size, like `mxc://a/b@96`.
  final String key;

  /// Finds the thumbnail's download URL. Only called when the file isn't
  /// on disk, so a cached avatar needs no network at all.
  final Future<Uri> Function() url;

  /// Sends the thumbnail request.
  final http.Client httpClient;

  /// The access token for authenticated media.
  final String? Function() token;

  const AvatarImage({
    required this.key,
    required this.url,
    required this.httpClient,
    required this.token,
  });

  @override
  Future<AvatarImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(AvatarImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1,
      debugLabel: key.key,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    var bytes = await AvatarDiskCache.read(key);
    final fromDisk = bytes != null;
    if (bytes == null) {
      final uri = await url();
      if (uri.toString().isEmpty) throw StateError('No thumbnail URL');
      final token = this.token();
      final response = await httpClient.get(
        uri,
        headers: {if (token != null) 'authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw NetworkImageLoadException(
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      bytes = response.bodyBytes;
    }
    final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    // Only keep what decoded, so a broken download isn't saved.
    if (!fromDisk) unawaited(AvatarDiskCache.write(key, bytes));
    return codec;
  }

  @override
  bool operator ==(Object other) => other is AvatarImage && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'AvatarImage("$key")';
}
