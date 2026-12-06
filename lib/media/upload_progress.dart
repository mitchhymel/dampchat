import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'platform/upload_send.dart';

/// How far along one attachment's upload is.
@immutable
class UploadState {
  /// Bytes of the file sent to the server so far.
  final int sent;

  /// Size of the upload in bytes, 0 until it starts (while the SDK makes a
  /// thumbnail or encrypts the file).
  final int total;

  const UploadState({this.sent = 0, this.total = 0});

  bool get started => total > 0;

  /// 0..1, or null before the upload starts.
  double? get fraction => started ? (sent / total).clamp(0.0, 1.0) : null;
}

/// Upload progress of attachments being sent, by the transaction id of
/// their placeholder event (which is the event's id until the server
/// accepts it). The message list reads this to draw a progress bar.
class UploadProgress {
  UploadProgress._();

  static final _byTxid = <String, ValueNotifier<UploadState>>{};

  /// Progress of the upload whose local echo has [eventId], if one is
  /// running.
  static ValueListenable<UploadState>? of(String eventId) => _byTxid[eventId];

  /// Runs [send] (which uploads the file for [txid]) so that the upload
  /// request reports its progress under [txid].
  static Future<T> track<T>(String txid, Future<T> Function() send) async {
    final notifier = ValueNotifier(const UploadState());
    _byTxid[txid] = notifier;
    try {
      return await runZoned(send, zoneValues: {_zoneKey: notifier});
    } finally {
      _byTxid.remove(txid);
      // Listeners may still be reading it this frame.
      scheduleMicrotask(notifier.dispose);
    }
  }
}

final _zoneKey = Object();

/// Wraps the Matrix client's HTTP client so media uploads made inside
/// [UploadProgress.track] report how many bytes have gone out. Other
/// requests pass through untouched.
class ProgressHttpClient extends http.BaseClient {
  final http.Client _inner;

  ProgressHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final notifier = Zone.current[_zoneKey];
    if (notifier is! ValueNotifier<UploadState> ||
        request is! http.Request ||
        request.method != 'POST' ||
        !request.url.path.endsWith('/media/v3/upload')) {
      return _inner.send(request);
    }
    // The thumbnail goes up after the file; once the file is done the bar
    // stays full rather than restarting for it.
    final current = notifier.value;
    final isThumbnail = current.started && current.sent >= current.total;
    final body = request.bodyBytes;
    void report(int sent) {
      if (isThumbnail) return;
      try {
        notifier.value = UploadState(sent: sent, total: body.length);
      } catch (_) {
        // Disposed: the send finished or failed meanwhile.
      }
    }

    report(0);
    return sendWithProgress(_inner, request, body, report);
  }

  @override
  void close() => _inner.close();
}
