import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Largest upload we accept. Notification sounds should be a few seconds.
const maxCustomSoundBytes = 5 * 1024 * 1024;

const _android = MethodChannel('dampchat/notification_sounds');

/// Copies the upload into the app's own folder. On Android it is also
/// added to the system's Notifications sounds (MediaStore), because a
/// notification channel can only play a sound the system can read; that
/// gives back a content:// URI.
Future<({String file, String? androidUri})> saveCustomSound(
  Uint8List bytes, {
  required String name,
  required String mimeType,
  required int version,
}) async {
  final dir = Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'notification_sounds',
    ),
  );
  await dir.create(recursive: true);
  var ext = p.extension(name).toLowerCase();
  if (ext.isEmpty) ext = '.ogg';
  final file = File(p.join(dir.path, 'custom_$version$ext'));
  await file.writeAsBytes(bytes, flush: true);

  String? uri;
  if (defaultTargetPlatform == TargetPlatform.android) {
    try {
      uri = await _android.invokeMethod<String>('install', {
        'path': file.path,
        'name': 'dampchat ${p.basenameWithoutExtension(name)}',
        'fileName': 'dampchat_custom_$version$ext',
        'mimeType': mimeType,
      });
    } catch (e) {
      Logs().w('Could not add the sound to Android notification sounds', e);
    }
  }
  return (file: file.path, androidUri: uri);
}

Future<void> deleteCustomSound({String? file, String? androidUri}) async {
  if (file != null) {
    try {
      await File(file).delete();
    } catch (_) {}
  }
  if (androidUri != null && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await _android.invokeMethod<void>('remove', {'uri': androidUri});
    } catch (_) {}
  }
}
