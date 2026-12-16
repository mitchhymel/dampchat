import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

import '../media/upload_progress.dart';
import 'send_failures.dart';

/// Sends again, without the user doing anything, messages that didn't go
/// for a reason that passes by itself:
///
/// * The app was closed, killed or suspended while messages were still
///   waiting their turn to send (several sent quickly queue up behind each
///   other, and a server rate limit makes them wait seconds each). The SDK
///   doesn't send those again on the next start; they stayed "Sending" or
///   "Not sent". They're sent once the app starts again.
/// * The connection dropped, or the app was in the background for longer
///   than the SDK keeps trying (a minute). They're sent again after the
///   next sync that reaches the server.
///
/// Each message is sent with its original transaction id, so a message the
/// server did get isn't posted twice. One per account, started by the home
/// page.
class AutoResend {
  static final _instances = Expando<AutoResend>();

  static AutoResend of(Client client) =>
      _instances[client] ??= AutoResend._(client);

  /// How many times a message is sent again on its own before it's left
  /// for the user to retry.
  static const maxAttempts = 3;

  /// Messages older than this when the app starts are left as they are:
  /// the user may no longer want them sent.
  static const maxAge = Duration(hours: 24);

  final Client client;
  StreamSubscription<SyncStatusUpdate>? _syncSub;
  final _attempts = <String, int>{};
  final _waiting = <(String, String)>[];
  bool _running = false;

  AutoResend._(this.client) {
    _syncSub = client.onSyncStatus.stream.listen((update) {
      if (update.status == SyncStatus.finished) unawaited(_resendFailed());
    });
    unawaited(_resendInterrupted());
  }

  @visibleForTesting
  void dispose() => _syncSub?.cancel();

  /// Messages left sending when the app last closed.
  Future<void> _resendInterrupted() async {
    try {
      await client.roomsLoading;
      final now = DateTime.now();
      for (final room in List.of(client.rooms)) {
        if (room.membership != Membership.join) continue;
        final events = await client.database.getEventList(
          room,
          onlySending: true,
        );
        // Oldest first, so they go in the order they were written.
        for (final event in events.reversed) {
          if (!event.status.isSending) continue;
          if (now.difference(event.originServerTs) > maxAge) continue;
          final txid = SendFailures.txidOf(event);
          // Being sent right now by this run of the app.
          if (room.sendingQueueEventsByTxId.contains(txid)) continue;
          if (UploadProgress.of(event.eventId) != null) continue;
          // A file that hadn't finished uploading needs its bytes, which
          // aren't kept; it shows as not sent, for the user to attach again.
          if (_isUnuploadedFile(event)) continue;
          _waiting.add((txid, room.id));
        }
      }
    } catch (e, s) {
      Logs().w('Could not look for unsent messages', e, s);
    }
    if (_waiting.isNotEmpty) {
      Logs().i('Sending ${_waiting.length} message(s) left unsent last time');
    }
    await _run();
  }

  static bool _isUnuploadedFile(Event event) =>
      {
        MessageTypes.Image,
        MessageTypes.Video,
        MessageTypes.Audio,
        MessageTypes.File,
      }.contains(event.messageType) &&
      !event.content.containsKey('url') &&
      !event.content.containsKey('file');

  /// Failed sends that should work now that a sync reached the server.
  Future<void> _resendFailed() async {
    if (_running) return;
    final failed = SendFailures.takeTransient();
    if (failed.isEmpty) return;
    _waiting.addAll(failed);
    // A short pause, so a server that was rate limiting has room again.
    await Future<void>.delayed(const Duration(seconds: 2));
    await _run();
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    try {
      while (_waiting.isNotEmpty) {
        final (txid, roomId) = _waiting.removeAt(0);
        await _resend(txid, roomId);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _resend(String txid, String roomId) async {
    final room = client.getRoomById(roomId);
    if (room == null || room.membership != Membership.join) return;
    if (room.sendingQueueEventsByTxId.contains(txid)) return;
    final attempts = (_attempts[txid] ?? 0) + 1;
    if (attempts > maxAttempts) return;
    _attempts[txid] = attempts;
    try {
      final event = await client.database.getEventById(txid, room);
      // Sent meanwhile, deleted, or sent again by the user.
      if (event == null || event.status.isSent) return;
      if (room.sendingQueueEventsByTxId.contains(txid)) return;
      Logs().i('Sending an unsent message again (attempt $attempts)');
      final failure = await SendFailures.retry(event);
      if (failure == null) _attempts.remove(txid);
    } catch (e, s) {
      Logs().w('Could not send a message again', e, s);
    }
  }
}
