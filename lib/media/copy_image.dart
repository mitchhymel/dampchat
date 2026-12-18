import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'gif_links.dart';
import 'media_cache.dart';
import 'platform/clipboard_write.dart';

/// An image a message can be copied as: its image or sticker attachment,
/// or the GIF behind a lone GIF link (what the GIF picker sends).
class CopyableImage {
  /// The image's bytes, downloaded (and decrypted) if needed.
  final Future<Uint8List> Function() load;

  /// Name for the copy, without an extension.
  final String name;

  const CopyableImage({required this.load, required this.name});

  /// The image [event] can be copied as, if any. [text] is the message's
  /// plain text, for GIF links.
  static CopyableImage? of(Event event, {String? text}) {
    if (event.status.isSending || event.status.isError) return null;
    final type = event.messageType;
    if (type == MessageTypes.Image || event.type == EventTypes.Sticker) {
      return CopyableImage(
        load: () async => (await MediaCache.loadImage(event)).bytes,
        name: _stem(event.body),
      );
    }
    if (text != null) {
      final links = gifLinksIn(text, max: 2);
      if (links.length == 1) {
        return CopyableImage(
          load: () => GifLinkCache.load(links.single),
          name: 'gif',
        );
      }
    }
    return null;
  }

  static String _stem(String name) {
    final base = name.split(RegExp(r'[\\/]')).last;
    final dot = base.lastIndexOf('.');
    final stem = (dot > 0 ? base.substring(0, dot) : base)
        .replaceAll(RegExp(r'[<>:"|?*\x00-\x1f]'), '')
        .trim();
    if (stem.isEmpty) return 'image';
    return stem.length > 60 ? stem.substring(0, 60) : stem;
  }
}

/// Copies [image] to the system clipboard and says so in a snackbar
/// (unless the system shows its own confirmation, as Android 13+ does).
///
/// What goes on the clipboard, by platform:
/// - Windows: PNG and a bitmap for most apps, plus for GIFs the GIF itself
///   and a file, so apps like Discord paste it still animated.
/// - Android: a content URI to the original file, so GIFs stay animated.
/// - iOS: PNG, plus the GIF itself for GIFs.
/// - Linux: the picture (GTK).
/// - Web: PNG, the only image type browsers allow, so GIFs are still.
Future<void> copyImageToClipboard(
  BuildContext context,
  CopyableImage image,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void snack(String text) =>
      messenger?.showSnackBar(SnackBar(content: Text(text)));

  try {
    if (kIsWeb) {
      // No await before this: Safari only allows the write in the click.
      await writeWebClipboardPng(image.load().then(_toPng));
      snack('Image copied');
      return;
    }
    final bytes = await image.load();
    final format = _ImageFormat.sniff(bytes);
    final systemConfirms = await _ClipboardWriter.write(
      bytes,
      format,
      image.name,
    );
    if (!systemConfirms) snack('Image copied');
  } catch (e, s) {
    Logs().w('Copying image failed', e, s);
    snack("Couldn't copy the image");
  }
}

enum _ImageFormat {
  gif('gif'),
  png('png'),
  jpeg('jpg'),
  webp('webp'),
  other('png');

  final String extension;
  const _ImageFormat(this.extension);

  static _ImageFormat sniff(Uint8List b) {
    bool starts(List<int> sig, [int at = 0]) {
      if (b.length < at + sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (b[at + i] != sig[i]) return false;
      }
      return true;
    }

    if (starts([0x47, 0x49, 0x46, 0x38])) return gif; // GIF8
    if (starts([0x89, 0x50, 0x4E, 0x47])) return png;
    if (starts([0xFF, 0xD8, 0xFF])) return jpeg;
    if (starts([0x52, 0x49, 0x46, 0x46]) &&
        starts([0x57, 0x45, 0x42, 0x50], 8)) {
      return webp;
    }
    return other;
  }
}

/// Talks to `dampchat/clipboard` in the native runners (see
/// clipboard_image.dart for the reading side).
class _ClipboardWriter {
  static const _channel = MethodChannel('dampchat/clipboard');

  /// Whether the system shows its own "copied" confirmation.
  static Future<bool> write(
    Uint8List bytes,
    _ImageFormat format,
    String name,
  ) async {
    final isGif = format == _ImageFormat.gif;
    final Map<String, Object?> args;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // Apps read the file through a content URI, in its own format.
        final keep = format != _ImageFormat.other;
        args = {
          'path': await writeClipboardFile(
            keep ? bytes : await _toPng(bytes),
            '$name.${format.extension}',
          ),
          'mimeType': keep ? 'image/${format.name}' : 'image/png',
        };
      case TargetPlatform.windows:
        final decoded = await _decode(bytes);
        args = {
          'png': decoded.png,
          'dib': decoded.dib,
          if (isGif) 'gif': bytes,
          if (isGif) 'path': await writeClipboardFile(bytes, '$name.gif'),
        };
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        args = {'png': await _toPng(bytes), if (isGif) 'gif': bytes};
      case TargetPlatform.linux:
        args = {'png': await _toPng(bytes)};
      case TargetPlatform.fuchsia:
        throw UnsupportedError('No clipboard images on Fuchsia');
    }
    return await _channel.invokeMethod<bool>('writeImage', args) ?? false;
  }
}

/// [bytes] (the first frame, for GIFs) as a PNG.
Future<Uint8List> _toPng(Uint8List bytes) async {
  if (_ImageFormat.sniff(bytes) == _ImageFormat.png) return bytes;
  return (await _decode(bytes, dib: false)).png;
}

/// The first frame of [bytes] as a PNG and, if [dib], as a Windows
/// device-independent bitmap (CF_DIB: a BITMAPINFOHEADER, then 32-bit BGRA
/// rows from the bottom up).
Future<({Uint8List png, Uint8List? dib})> _decode(
  Uint8List bytes, {
  bool dib = true,
}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('PNG encoding failed');
    Uint8List? bitmap;
    if (dib) {
      final rgba = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (rgba == null) throw StateError('Bitmap encoding failed');
      bitmap = _rgbaToDib(rgba.buffer.asUint8List(), image.width, image.height);
    }
    return (png: png.buffer.asUint8List(), dib: bitmap);
  } finally {
    image.dispose();
  }
}

Uint8List _rgbaToDib(Uint8List rgba, int width, int height) {
  const header = 40;
  final stride = width * 4;
  final out = Uint8List(header + stride * height);
  ByteData.sublistView(out)
    ..setUint32(0, header, Endian.little) // biSize
    ..setInt32(4, width, Endian.little)
    ..setInt32(8, height, Endian.little) // positive: bottom-up
    ..setUint16(12, 1, Endian.little) // planes
    ..setUint16(14, 32, Endian.little) // bits per pixel
    ..setUint32(16, 0, Endian.little) // BI_RGB
    ..setUint32(20, stride * height, Endian.little);
  for (var y = 0; y < height; y++) {
    final src = y * stride;
    final dst = header + (height - 1 - y) * stride;
    for (var x = 0; x < stride; x += 4) {
      out[dst + x] = rgba[src + x + 2]; // B
      out[dst + x + 1] = rgba[src + x + 1]; // G
      out[dst + x + 2] = rgba[src + x]; // R
      out[dst + x + 3] = rgba[src + x + 3]; // A
    }
  }
  return out;
}
