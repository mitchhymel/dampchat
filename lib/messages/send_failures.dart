import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

import '../media/attachment_sender.dart';
import '../media/media_info.dart';
import '../media/platform/unsent_files.dart';
import '../media/upload_progress.dart';
import 'guarded_content.dart';

/// Why a message wasn't sent, in words a person can act on.
@immutable
class SendFailure {
  /// One short sentence, e.g. "It's bigger than this server allows (50 MB)."
  final String reason;

  /// False when trying again can't help (the file is too big, the user
  /// can't post here) or can't be done (the file is gone).
  final bool canRetry;

  /// The connection dropped, the app was suspended or the server was busy
  /// or rate limiting: sending again later should work without the user
  /// doing anything, so [AutoResend] does.
  final bool transient;

  const SendFailure(
    this.reason, {
    this.canRetry = true,
    this.transient = false,
  });
}

/// Messages that failed to send: why, and what's needed to send them
/// again. Keyed by transaction id, which is the local echo's event id
/// until the server accepts it.
class SendFailures {
  SendFailures._();

  static final _reasons = <String, SendFailure>{};

  /// Room ids of failed sends that were [SendFailure.transient], by
  /// transaction id, in the order they failed. [AutoResend] sends them
  /// again once the server can be reached.
  static final _transient = <String, String>{};

  /// Ticks when a send fails for a transient reason.
  static final transientFailures = ValueNotifier<int>(0);

  /// The failed transient sends, oldest first, as (txid, room id), and
  /// forgets them.
  static List<(String, String)> takeTransient() {
    final list = [for (final e in _transient.entries) (e.key, e.value)];
    _transient.clear();
    return list;
  }

  /// Attachment bytes for retries, while the app runs. Failed ones are also
  /// saved to disk on native platforms so Retry works after a restart.
  static final _files = <String, Uint8List>{};

  /// Ticks whenever a reason is recorded or cleared, so rows can redraw.
  static final changes = ValueNotifier<int>(0);

  static void _changed() => changes.value++;

  /// The local echo's transaction id.
  static String txidOf(Event event) => event.transactionId ?? event.eventId;

  /// Keeps [bytes] of an attachment being sent under [txid], so a failed
  /// send can be retried.
  static void keepFile(String txid, Uint8List bytes) => _files[txid] = bytes;

  /// The attachment was sent: nothing to keep.
  static void sent(String txid) {
    _files.remove(txid);
    _transient.remove(txid);
    UploadProgress.forget(txid);
    if (_reasons.remove(txid) != null) _changed();
    unawaited(deleteUnsentFile(txid).catchError((_) {}));
  }

  /// Records why [txid] failed. Attachments kept with [keepFile] are saved
  /// to disk too, so they can be retried later.
  static void failed(
    String txid,
    Object? error, {
    Client? client,
    String? roomId,
  }) {
    // When the SDK gave up without saying why, use what the server said.
    final refused = UploadProgress.sendErrorOf(txid);
    final failure = _reasons[txid] = describeSendError(
      error ?? (refused is MatrixException ? refused : null),
      uploadStatus:
          UploadProgress.lastStatusOf(txid) ??
          (refused is int ? refused : null),
      client: client,
    );
    if (failure.transient && roomId != null) {
      _transient.remove(txid);
      _transient[txid] = roomId;
      transientFailures.value++;
    } else {
      _transient.remove(txid);
    }
    final bytes = _files[txid];
    if (bytes != null && _reasons[txid]!.canRetry) {
      unawaited(
        saveUnsentFile(txid, bytes).catchError((Object e) {
          Logs().w('Could not keep the unsent file', e);
        }),
      );
    }
    _changed();
  }

  static bool _isFile(Event event) => {
    MessageTypes.Image,
    MessageTypes.Video,
    MessageTypes.Audio,
    MessageTypes.File,
  }.contains(event.messageType);

  /// Why [event] (which has failed) wasn't sent. Messages that failed
  /// before the app last started have no recorded reason.
  static SendFailure reasonFor(Event event) {
    final txid = txidOf(event);
    final known = _reasons[txid];
    if (known != null) return known;
    if (_isFile(event) && _files[txid] == null && kIsWeb) {
      return const SendFailure(
        "It didn't finish sending before the app was closed, and the "
        'browser keeps no copy of the file. Attach it again to resend.',
        canRetry: false,
      );
    }
    return const SendFailure(
      "It didn't finish sending. dampchat may have been closed, or the "
      'server was unreachable.',
    );
  }

  /// Tries [event] again. Returns null when it went, or the new reason.
  static Future<SendFailure?> retry(Event event) async {
    final room = event.room;
    final txid = txidOf(event);
    if (_reasons.remove(txid) != null) _changed();

    // A file whose upload finished only needs the message sent again.
    final uploaded =
        event.content.containsKey('url') || event.content.containsKey('file');
    if (_isFile(event) && !uploaded) {
      var bytes = _files[txid];
      bytes ??= await loadUnsentFile(txid).catchError((_) => null);
      if (bytes == null) {
        const gone = SendFailure(
          "The file is no longer kept on this device. Delete this and "
          'attach it again.',
          canRetry: false,
        );
        _reasons[txid] = gone;
        _changed();
        return gone;
      }
      _files[txid] = bytes;
      // sendFileEvent keeps its extraContent (caption, relations) in the
      // local echo's unsigned data.
      final extra = event.unsigned?.tryGetMap<String, dynamic>('extra_content');
      final name =
          event.content.tryGet<String>('filename') ??
          event.content.tryGet<String>('body') ??
          'file';
      try {
        await sendAttachmentBytes(
          room,
          bytes: bytes,
          name: name,
          txid: txid,
          extraContent: extra,
        );
        return null;
      } catch (_) {
        // sendAttachmentBytes recorded why.
        return _reasons[txid];
      }
    }

    if (isEmptiedMessage(event.type, event.content)) {
      // Sending it would post an empty message.
      const lost = SendFailure(
        'What this message said was lost before it was sent. Delete it and '
        'write it again.',
        canRetry: false,
      );
      _reasons[txid] = lost;
      _transient.remove(txid);
      _changed();
      return lost;
    }
    try {
      // Not Event.sendAgain: for files it looks for a copy in the SDK's
      // file cache, which this app doesn't keep, and drops the message.
      final id = await room.sendEvent(
        GuardedContent(Map<String, dynamic>.of(event.content)),
        type: event.type,
        txid: txid,
      );
      if (id != null) {
        sent(txid);
        return null;
      }
      failed(txid, null, client: room.client, roomId: room.id);
    } catch (e) {
      failed(txid, e, client: room.client, roomId: room.id);
    }
    return _reasons[txid];
  }

  /// Removes the unsent [event] from the timeline and this device.
  static Future<void> delete(Event event) async {
    final txid = txidOf(event);
    _files.remove(txid);
    _transient.remove(txid);
    UploadProgress.forget(txid);
    if (_reasons.remove(txid) != null) _changed();
    await deleteUnsentFile(txid).catchError((_) {});
    await event.cancelSend();
  }
}

/// Turns what a failed send threw into a reason a person can act on.
/// [uploadStatus] is the HTTP status of the last upload request, when the
/// message was an attachment. A null [error] means the SDK gave up without
/// saying why.
SendFailure describeSendError(
  Object? error, {
  int? uploadStatus,
  Client? client,
}) {
  if (error is FileTooBigMatrixException) {
    return SendFailure(
      "It's ${formatBytes(error.actualFileSize)}, bigger than this server "
      'allows (${formatBytes(error.maxFileSize)}).',
      canRetry: false,
    );
  }
  if (uploadStatus == 413 ||
      (error is MatrixException && error.error == MatrixError.M_TOO_LARGE)) {
    return const SendFailure(
      'The server refused it as too large. It may allow smaller files than '
      'it says.',
      canRetry: false,
    );
  }
  if (error is EventTooLarge) {
    return SendFailure(
      'The message is too long (${formatBytes(error.actualSize)}, the limit '
      'is ${formatBytes(error.maxSize)}).',
      canRetry: false,
    );
  }
  if (error is MatrixException) {
    switch (error.error) {
      case MatrixError.M_FORBIDDEN:
        return SendFailure(
          "You aren't allowed to post here (${error.errorMessage}).",
        );
      case MatrixError.M_LIMIT_EXCEEDED:
        return const SendFailure(
          'The server says you are sending too fast. It will be sent again '
          'in a moment.',
          transient: true,
        );
      case MatrixError.M_UNKNOWN_TOKEN
          when error.raw['soft_logout'] == true ||
              client?.accessTokenExpiresAt != null:
        // The access token expired (they last 5 minutes when the server
        // gives refresh tokens); the sync renews it.
        return const SendFailure(
          'The session was being renewed. It will be sent again in a '
          'moment.',
          transient: true,
        );
      case MatrixError.M_UNKNOWN_TOKEN:
        return const SendFailure(
          'You were signed out on this device. Sign in again, then retry.',
        );
      default:
        return SendFailure('The server refused it: ${error.errorMessage}');
    }
  }
  if (uploadStatus != null && uploadStatus >= 500) {
    return SendFailure(
      'The server had a problem (HTTP $uploadStatus). Try again later.',
      transient: true,
    );
  }
  if (uploadStatus != null && uploadStatus >= 400) {
    return SendFailure('The server refused it (HTTP $uploadStatus).');
  }
  if (error is TimeoutException || _isNetworkError(error)) {
    return const SendFailure(
      "Couldn't reach the server. It will be sent again once it can be "
      'reached.',
      transient: true,
    );
  }
  if (error != null) {
    final text = error.toString();
    if (text.contains('encrypt') ||
        text.contains('olm') ||
        text.contains('megolm')) {
      return SendFailure("It couldn't be encrypted: $text");
    }
    return SendFailure('Something went wrong: $text');
  }
  if (client?.onSyncStatus.value?.status == SyncStatus.error) {
    return const SendFailure(
      "Couldn't reach the server. It will be sent again once it can be "
      'reached.',
      transient: true,
    );
  }
  // The SDK gave up without a word from the server: it couldn't be
  // reached in time (the app was in the background, say).
  return const SendFailure(
    "The server didn't answer in time. It will be sent again once it can "
    'be reached.',
    transient: true,
  );
}

bool _isNetworkError(Object? e) {
  if (e is http.ClientException) return true;
  // dart:io's SocketException, HttpException, HandshakeException, without
  // importing dart:io on web.
  final type = e.runtimeType.toString();
  return type.contains('Socket') ||
      type.contains('HttpException') ||
      type.contains('Handshake');
}
