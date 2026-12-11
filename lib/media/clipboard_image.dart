import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import 'gif_links.dart';

/// What pasting an image puts in the composer.
sealed class PastedImage {
  const PastedImage();
}

/// Image bytes to send as an attachment.
class PastedImageFile extends PastedImage {
  final Uint8List bytes;
  final String name;
  const PastedImageFile(this.bytes, this.name);
}

/// A link to a GIF (e.g. a GIF copied from a browser or the Windows emoji
/// panel), pasted as text so it shows inline like any GIF link.
class PastedGifLink extends PastedImage {
  final String url;
  const PastedGifLink(this.url);
}

/// Reads images from the system clipboard. Flutter's own clipboard only
/// does text, so this talks to a small channel in the iOS, Windows and
/// Linux runners (`dampchat/clipboard`), which prefer GIF data so
/// animations survive (Linux gives PNG only). Android doesn't need it:
/// keyboards insert GIFs directly, and copied images paste as files.
class ClipboardImages {
  ClipboardImages._();

  static const _channel = MethodChannel('dampchat/clipboard');

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Whether the clipboard holds an image. Doesn't read it, so iOS doesn't
  /// ask the user for permission.
  static Future<bool> hasImage() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasImage') ?? false;
    } catch (e) {
      Logs().v('Clipboard hasImage failed', e);
      return false;
    }
  }

  /// The image on the clipboard, or null if there's none (paste text).
  /// Unless [evenWithText], a clipboard that also holds text (copied from
  /// Office or a web page, which add pictures of it) counts as text.
  static Future<PastedImage?> read({bool evenWithText = false}) async {
    if (!supported) return null;
    final Map<String, Object?>? result;
    try {
      result = await _channel.invokeMapMethod<String, Object?>('readImage');
    } catch (e) {
      Logs().w('Clipboard readImage failed', e);
      return null;
    }
    if (result == null) return null;
    final m = result;
    if (!evenWithText && m['hasText'] == true) return null;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    Uint8List? bytes(String key) {
      final v = m[key];
      return v is Uint8List && v.isNotEmpty ? v : null;
    }

    final gif = bytes('gif');
    if (gif != null) return PastedImageFile(gif, 'gif-$stamp.gif');
    final file = bytes('file');
    final fileName = m['fileName'];
    if (file != null && fileName is String) {
      return PastedImageFile(file, fileName);
    }
    final url = m['url'];
    if (url is String && gifSourceFor(url) != null) return PastedGifLink(url);
    final png = bytes('png');
    if (png != null) return PastedImageFile(png, 'image-$stamp.png');
    final jpeg = bytes('jpeg');
    if (jpeg != null) return PastedImageFile(jpeg, 'image-$stamp.jpg');
    return null;
  }
}
