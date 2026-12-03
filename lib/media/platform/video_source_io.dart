import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// Writes [bytes] to a private temp file and opens it. The file is removed
/// again when the controller is disposed.
Future<VideoPlayerController> videoControllerFromBytes(
  Uint8List bytes, {
  required String name,
  String? mimeType,
}) async {
  final dir = Directory(
    p.join((await getTemporaryDirectory()).path, 'dampchat_media'),
  );
  await dir.create(recursive: true);
  final ext = p.extension(name);
  final file = File(
    p.join(
      dir.path,
      '${DateTime.now().microsecondsSinceEpoch}${ext.isEmpty ? '.mp4' : ext}',
    ),
  );
  await file.writeAsBytes(bytes, flush: true);
  return _TempFileController(file);
}

/// Deletes the temp file once the controller is no longer needed.
class _TempFileController extends VideoPlayerController {
  final File _file;

  _TempFileController(this._file) : super.file(_file);

  @override
  Future<void> dispose() async {
    await super.dispose();
    try {
      await _file.delete();
    } catch (_) {
      // On Windows the player may still hold the file briefly; the OS
      // temp folder cleanup will get it.
    }
  }
}
