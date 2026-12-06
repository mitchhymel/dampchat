import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

import '../formatting/send_formatted.dart';
import 'media_info.dart';
import 'upload_progress.dart';

/// Which picker to open.
enum AttachmentKind {
  /// Photos and videos (the photo library on iOS and Android).
  media,

  /// Any file.
  file,
}

/// Lets the user pick one or more files and sends each to [room]. In
/// encrypted rooms the SDK encrypts the file before uploading it; images
/// get a thumbnail and their size computed first.
Future<void> pickAndSendAttachments(
  BuildContext context,
  Room room,
  AttachmentKind kind, {
  MessageTarget target = MessageTarget.none,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final List<PlatformFile> picked;
  try {
    picked = await FilePicker.pickFiles(
      type: kind == AttachmentKind.media ? FileType.media : FileType.any,
    );
  } catch (e, s) {
    Logs().w('File picker failed', e, s);
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't open the file picker: $e")),
    );
    return;
  }
  await sendAttachments(messenger, room, [
    for (final p in picked) AttachmentSource(p.name, p.readAsBytes),
  ], target: target);
}

/// A file to send, read only when its turn comes.
class AttachmentSource {
  final String name;
  final Future<Uint8List> Function() read;

  const AttachmentSource(this.name, this.read);

  AttachmentSource.bytes(this.name, Uint8List bytes)
    : read = (() async => bytes);
}

/// Sends [files] to [room] one after another, in order, telling the user
/// through [messenger] about any that fail. Each shows in the timeline
/// with an upload progress bar while it goes up.
Future<void> sendAttachments(
  ScaffoldMessengerState messenger,
  Room room,
  List<AttachmentSource> files, {
  MessageTarget target = MessageTarget.none,
}) async {
  for (final f in files) {
    try {
      final bytes = await f.read();
      await sendAttachmentBytes(
        room,
        bytes: bytes,
        name: f.name,
        target: target,
      );
    } on FileTooBigMatrixException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${f.name} is too big for this server (limit '
            '${formatBytes(e.maxFileSize)}).',
          ),
        ),
      );
    } catch (e, s) {
      Logs().w('Sending ${f.name} failed', e, s);
      messenger.showSnackBar(
        SnackBar(content: Text("Couldn't send ${f.name}: $e")),
      );
    }
  }
}

/// Sends [bytes] as an image, video, audio or file message depending on
/// its type.
Future<void> sendAttachmentBytes(
  Room room, {
  required Uint8List bytes,
  required String name,
  MessageTarget target = MessageTarget.none,
}) async {
  // Trust the extension first: sniffing the header misreads WebM videos as
  // audio/weba, for one.
  final mimeType =
      lookupMimeType(name) ??
      lookupMimeType(name, headerBytes: bytes) ??
      'application/octet-stream';
  var file = MatrixFile.fromMimeType(
    bytes: bytes,
    name: name,
    mimeType: mimeType,
  );
  if (file is MatrixImageFile) {
    // Width, height and blurhash, so other clients can lay the image out
    // before it loads.
    file = await MatrixImageFile.create(
      bytes: bytes,
      name: name,
      mimeType: mimeType,
      nativeImplementations: room.client.nativeImplementations,
    );
  }
  final relatesTo = target.relatesTo;
  // Our own transaction id, so the placeholder event can find its upload
  // progress.
  final txid = room.client.generateUniqueTransactionId();
  await UploadProgress.track(
    txid,
    () => room.sendFileEvent(
      file,
      txid: txid,
      extraContent: relatesTo == null ? null : {'m.relates_to': relatesTo},
    ),
  );
}

/// Sends an image from the keyboard or clipboard, telling the user if it
/// fails.
Future<void> sendInsertedImage(
  BuildContext context,
  Room room,
  Uint8List bytes,
  String name, {
  MessageTarget target = MessageTarget.none,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await sendAttachmentBytes(room, bytes: bytes, name: name, target: target);
  } on FileTooBigMatrixException catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'That image is too big for this server (limit '
          '${formatBytes(e.maxFileSize)}).',
        ),
      ),
    );
  } catch (e, s) {
    Logs().w('Sending $name failed', e, s);
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't send the image: $e")),
    );
  }
}
