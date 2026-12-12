import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;

import '../media/attachment_sender.dart';

/// Files and text another app shared to dampchat through the system share
/// sheet (Android's Sharesheet, iOS's share sheet).
@immutable
class SharedContent {
  final List<AttachmentSource> files;

  /// Shared text or a link, if any.
  final String text;

  const SharedContent({this.files = const [], this.text = ''});

  bool get isEmpty => files.isEmpty && text.trim().isEmpty;

  SharedContent merge(SharedContent other) => SharedContent(
    files: [...files, ...other.files],
    text: [
      text,
      other.text,
    ].where((t) => t.trim().isNotEmpty).join('\n'),
  );
}

/// Receives what other apps share to dampchat.
///
/// Android: MainActivity takes ACTION_SEND / ACTION_SEND_MULTIPLE (forwarded
/// by ShareActivity) and copies shared content URIs into cache/shared.
/// iOS: the Share Extension (ios/ShareExtension) copies files into the App
/// Group's ShareInbox folder and opens dampchat; AppDelegate moves them into
/// the app's own temp folder. Both answer `take` on `dampchat/share` with a
/// list of `{files: [path], text: String}` and call `changed` when a share
/// arrives while dampchat is running.
///
/// The home page listens to [incoming] and asks which room to send it to.
class ShareReceiver with WidgetsBindingObserver {
  ShareReceiver._();

  static final instance = ShareReceiver._();

  static const _channel = MethodChannel('dampchat/share');

  /// A share waiting for the user to pick a room, or null.
  final incoming = ValueNotifier<SharedContent?>(null);

  bool _started = false;
  bool _taking = false;

  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Starts listening. Safe to call more than once.
  void start() {
    if (_started || !supported) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') unawaited(_take());
    });
    WidgetsBinding.instance.addObserver(this);
    unawaited(_take());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // iOS: the share extension may not manage to open the app, so look
    // for shares whenever it comes back.
    if (state == AppLifecycleState.resumed) unawaited(_take());
  }

  /// The waiting share, which is then gone.
  SharedContent? takeIncoming() {
    final content = incoming.value;
    incoming.value = null;
    return content;
  }

  Future<void> _take() async {
    if (_taking) return;
    _taking = true;
    try {
      final raw = await _channel.invokeListMethod<Object?>('take') ?? const [];
      var content = incoming.value ?? const SharedContent();
      for (final item in raw) {
        content = content.merge(parse(item));
      }
      if (!content.isEmpty) incoming.value = content;
    } catch (e) {
      Logs().w('Could not read shared content', e);
    } finally {
      _taking = false;
    }
  }

  /// One share as the platform sends it: `{files: [path], text: String}`.
  @visibleForTesting
  static SharedContent parse(Object? item) {
    if (item is! Map) return const SharedContent();
    final files = item['files'];
    final text = item['text'];
    return SharedContent(
      files: [
        if (files is List)
          for (final path in files.whereType<String>())
            if (FileSystemEntity.isFileSync(path))
              AttachmentSource(
                p.basename(path),
                () => File(path).readAsBytes(),
                length: () => File(path).length(),
              ),
      ],
      text: text is String ? text.trim() : '',
    );
  }
}

/// Hands a share to the room the user picked for it. The room's composer
/// takes it once open (or at once, if it's already open), so the files show
/// as pending attachments and the text as the message being written.
class ShareDelivery {
  ShareDelivery._();

  static final _waiting = <String, SharedContent>{};

  /// Bumped on every [deliver], for open rooms to look again.
  static final changes = ValueNotifier<int>(0);

  static void deliver(String roomId, SharedContent content) {
    final old = _waiting[roomId];
    _waiting[roomId] = old == null ? content : old.merge(content);
    changes.value++;
  }

  /// What was shared to [roomId], which is then gone.
  static SharedContent? takeFor(String roomId) => _waiting.remove(roomId);
}
