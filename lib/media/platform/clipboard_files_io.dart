import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;

import '../attachment_sender.dart';

const _channel = MethodChannel('dampchat/clipboard');

/// Whether [readClipboardFiles] can find anything on this platform. The
/// Windows (CF_HDROP), Linux (file URIs), Android (content URIs) and iOS
/// (pasteboard item providers) runners read copied files; Android and iOS
/// copy them into the app's cache first.
bool get clipboardFilesSupported => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.android ||
  TargetPlatform.iOS => true,
  _ => false,
};

/// Whether the clipboard holds copied files.
Future<bool> clipboardHasFiles() async {
  if (!clipboardFilesSupported) return false;
  try {
    return await _channel.invokeMethod<bool>('hasFiles') ?? false;
  } catch (e) {
    Logs().v('Clipboard hasFiles failed', e);
    return false;
  }
}

/// The files on the clipboard (folders are skipped), or an empty list.
/// Checks [clipboardHasFiles] first, which doesn't read the clipboard, so a
/// text paste doesn't show iOS's paste prompt (or Android's notice) twice.
Future<List<AttachmentSource>> readClipboardFiles() async {
  if (!await clipboardHasFiles()) return const [];
  final List<String> paths;
  try {
    paths = await _channel.invokeListMethod<String>('readFiles') ?? const [];
  } catch (e) {
    Logs().w('Clipboard readFiles failed', e);
    return const [];
  }
  return [
    for (final path in paths)
      if (FileSystemEntity.isFileSync(path))
        AttachmentSource(
          p.basename(path),
          () => File(path).readAsBytes(),
          length: () => File(path).length(),
        ),
  ];
}

/// Web only: native platforms paste through [readClipboardFiles].
VoidCallback listenForPastedFiles(
  bool Function(List<AttachmentSource> files) onFiles,
) => () {};
