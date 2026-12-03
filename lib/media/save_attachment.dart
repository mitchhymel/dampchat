import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'media_cache.dart';
import 'media_info.dart';

/// Downloads (and decrypts) [event]'s attachment and lets the user save it:
/// a save dialog on desktop and mobile, a browser download on web.
Future<void> saveAttachment(BuildContext context, Event event) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final file = await MediaCache.load(event);
    final saved = await FilePicker.saveFile(
      fileName: event.mediaFileName,
      bytes: file.bytes,
      mimeType: file.mimeType,
    );
    if (saved != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('Saved ${event.mediaFileName}')),
      );
    }
  } catch (e, s) {
    Logs().w('Saving attachment failed', e, s);
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't save the file: $e")),
    );
  }
}
