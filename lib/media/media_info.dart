import 'package:matrix/matrix.dart';

/// Typed access to the `info` block of an attachment event
/// (m.image / m.video / m.file / m.audio / m.sticker).
extension MediaInfo on Event {
  Map<String, Object?> get _info {
    final info = content['info'];
    return info is Map ? info.cast<String, Object?>() : const {};
  }

  int? get mediaWidth => _int(_info['w']);
  int? get mediaHeight => _int(_info['h']);
  int? get mediaSize => _int(_info['size']);

  Duration? get mediaDuration {
    final ms = _int(_info['duration']);
    return ms == null || ms <= 0 ? null : Duration(milliseconds: ms);
  }

  /// Width / height, when the sender told us both.
  double? get mediaAspectRatio {
    final w = mediaWidth, h = mediaHeight;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }

  /// The file's name. Newer clients put it in `filename` and use `body` as
  /// a caption (MSC2530); older ones put the name in `body`.
  String get mediaFileName {
    final filename = content['filename'];
    if (filename is String && filename.isNotEmpty) return filename;
    return body;
  }

  /// A caption sent with the file, if any.
  String? get mediaCaption {
    final filename = content['filename'];
    if (filename is! String || filename.isEmpty) return null;
    if (body.isEmpty || body == filename) return null;
    return body;
  }

  bool get isGif => attachmentMimetype == 'image/gif';

  static int? _int(Object? v) => switch (v) {
    int() => v,
    double() => v.round(),
    String() => int.tryParse(v),
    _ => null,
  };
}

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}
