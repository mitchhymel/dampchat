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
  return attachmentsFromPaths(paths);
}

/// Web only: native platforms paste through [readClipboardFiles].
VoidCallback listenForPastedFiles(
  bool Function(List<AttachmentSource> files) onFiles,
) => () {};

/// Attachments for files the platform copied into the app's temp folder.
List<AttachmentSource> attachmentsFromPaths(Iterable<String> paths) => [
  for (final path in paths)
    if (FileSystemEntity.isFileSync(path))
      AttachmentSource(
        p.basename(path),
        () => File(path).readAsBytes(),
        length: () => File(path).length(),
      ),
];

const _keyboardChannel = MethodChannel('dampchat/keyboard_paste');
final _keyboardPasteTargets = <bool Function(List<AttachmentSource>? files)>[];

/// iOS: images and files pasted by iOS itself rather than through Flutter's
/// menu, such as the keyboard's paste suggestion above the keys. [onPaste]
/// gets the files iOS handed over, or null when it should read the
/// clipboard (as Ctrl+V does); it answers whether it took the paste (the
/// composer with focus does). Returns a function that stops listening.
VoidCallback listenForKeyboardPaste(
  bool Function(List<AttachmentSource>? files) onPaste,
) {
  if (defaultTargetPlatform != TargetPlatform.iOS) return () {};
  if (_keyboardPasteTargets.isEmpty) {
    _keyboardChannel.setMethodCallHandler(_onKeyboardPaste);
  }
  _keyboardPasteTargets.add(onPaste);
  return () => _keyboardPasteTargets.remove(onPaste);
}

Future<void> _onKeyboardPaste(MethodCall call) async {
  final List<AttachmentSource>? files;
  switch (call.method) {
    case 'paste':
      files = null;
    case 'files':
      files = attachmentsFromPaths(
        (call.arguments as List? ?? const []).whereType<String>(),
      );
      if (files.isEmpty) return;
    default:
      return;
  }
  Logs().i(
    'Keyboard paste: ${files == null ? 'from clipboard' : '${files.length} file(s)'}',
  );
  // Newest composer first: a thread opened over a room gets it.
  for (final target in _keyboardPasteTargets.reversed.toList()) {
    if (target(files)) return;
  }
}
