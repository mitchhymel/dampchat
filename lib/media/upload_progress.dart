import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

import 'platform/upload_send.dart';

/// How far along one attachment's upload is.
@immutable
class UploadState {
  /// Bytes of the file sent to the server so far.
  final int sent;

  /// Size of the upload in bytes, 0 until it starts (while the SDK makes a
  /// thumbnail or encrypts the file).
  final int total;

  /// The user cancelled it; it's being stopped and taken out.
  final bool cancelling;

  const UploadState({this.sent = 0, this.total = 0, this.cancelling = false});

  bool get started => total > 0;

  /// The file has gone up; only the message itself is left to send, too
  /// late to cancel.
  bool get uploaded => started && sent >= total;

  /// 0..1, or null before the upload starts.
  double? get fraction => started ? (sent / total).clamp(0.0, 1.0) : null;
}

/// Upload progress of attachments being sent, by the transaction id of
/// their placeholder event (which is the event's id until the server
/// accepts it). The message list reads this to draw a progress bar.
class UploadProgress {
  UploadProgress._();

  static final _byTxid = <String, ValueNotifier<UploadState>>{};

  /// The HTTP status of the last upload request made for each transaction
  /// id, kept after the send ends so a failure can be explained (a reverse
  /// proxy's 413 says nothing the SDK can read).
  static final _lastStatus = <String, int>{};

  /// The HTTP status the last upload for [txid] got, if any.
  static int? lastStatusOf(String txid) => _lastStatus[txid];

  /// How the server last refused a message send (a PUT to `.../send/{type}/{txid}`)
  /// with each transaction id. The SDK gives up on most of these without
  /// saying why, so this is the only place the reason survives.
  static final _sendErrors = <String, Object>{};

  /// What the server answered when it last refused [txid]'s send: a
  /// [MatrixException], or the HTTP status as an int.
  static Object? sendErrorOf(String txid) => _sendErrors[txid];

  /// Forgets what's kept about [txid]'s requests.
  static void forget(String txid) {
    _lastStatus.remove(txid);
    _sendErrors.remove(txid);
  }

  /// Progress of the upload whose local echo has [eventId], if one is
  /// running.
  static ValueListenable<UploadState>? of(String eventId) => _byTxid[eventId];

  /// Fires when the user cancels the upload for each transaction id.
  static final _aborts = <String, Completer<void>>{};

  /// Transaction ids whose upload the user cancelled, until the sender
  /// has seen it with [takeCancelled].
  static final _cancelled = <String>{};

  /// Stops the upload for [txid]: the request in flight is aborted and any
  /// later one (the SDK retries, then uploads a thumbnail) is refused at
  /// once, so the send fails and the sender takes the message out.
  /// Does nothing once the file has finished uploading.
  static void cancel(String txid) {
    final notifier = _byTxid[txid];
    if (notifier == null || notifier.value.uploaded) return;
    _cancelled.add(txid);
    final s = notifier.value;
    notifier.value = UploadState(
      sent: s.sent,
      total: s.total,
      cancelling: true,
    );
    final abort = _aborts[txid];
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  /// Whether the user cancelled [txid]'s upload; forgets it.
  static bool takeCancelled(String txid) => _cancelled.remove(txid);

  /// Runs [send] (which uploads the file for [txid]) so that the upload
  /// request reports its progress under [txid] and can be cancelled.
  static Future<T> track<T>(String txid, Future<T> Function() send) async {
    final notifier = ValueNotifier(const UploadState());
    _byTxid[txid] = notifier;
    _aborts[txid] = Completer<void>();
    _cancelled.remove(txid);
    _lastStatus.remove(txid);
    try {
      return await runZoned(
        send,
        zoneValues: {_zoneKey: notifier, _txidKey: txid},
      );
    } finally {
      _byTxid.remove(txid);
      _aborts.remove(txid);
      // Listeners may still be reading it this frame.
      scheduleMicrotask(notifier.dispose);
    }
  }
}

final _zoneKey = Object();
final _txidKey = Object();

/// The matrix error code a cancelled upload answers with. The SDK stops
/// at a Matrix error, where a network error would make it retry for a
/// minute.
const cancelledUploadErrcode = 'COM.DAMPCHAT.UPLOAD_CANCELLED';

/// Thrown by [sendAttachmentBytes] when the user cancelled the upload and
/// the message was taken out of the timeline. Nothing to report.
class UploadCancelled implements Exception {
  const UploadCancelled();

  @override
  String toString() => 'Upload cancelled';
}

/// Wraps the Matrix client's HTTP client so media uploads made inside
/// [UploadProgress.track] report how many bytes have gone out. Other
/// requests pass through untouched.
class ProgressHttpClient extends http.BaseClient {
  final http.Client _inner;

  ProgressHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();

  /// The client this sends for, to renew its access token before a
  /// request goes out with an expired one. Set once the client is built.
  Client? client;

  /// Renew the token when it has less than this left.
  static const tokenMargin = Duration(seconds: 30);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await _ensureFreshToken(request);
    return _send0(request);
  }

  /// Access tokens from a login with a refresh token last 5 minutes on
  /// Synapse (and with Matrix Authentication Service). The SDK renews them
  /// only from its sync loop, which doesn't run while the app is in the
  /// background or the computer sleeps. Messages sent just after coming
  /// back went out with the expired token before the sync renewed it, and
  /// the server refused them: the first messages failed while later ones
  /// went. Renew it first, and send with the new one.
  Future<void> _ensureFreshToken(http.BaseRequest request) async {
    final client = this.client;
    if (client == null) return;
    final auth = request.headers['authorization'];
    if (auth == null || !auth.startsWith('Bearer ')) return;
    if (request.url.path.endsWith('/refresh')) return;
    final expiresAt = client.accessTokenExpiresAt;
    if (expiresAt == null ||
        expiresAt.difference(DateTime.now()) > tokenMargin) {
      return;
    }
    try {
      await client.ensureNotSoftLoggedOut(tokenMargin);
    } catch (e) {
      // The request goes as it is; the server says what's wrong.
      Logs().w('Could not renew the access token before a request', e);
      return;
    }
    final token = client.accessToken;
    if (token != null && auth != 'Bearer $token') {
      request.headers['authorization'] = 'Bearer $token';
    }
  }

  Future<http.StreamedResponse> _send0(http.BaseRequest request) {
    final segments = request.url.pathSegments;
    if (request.method == 'PUT' &&
        segments.length > 3 &&
        segments[segments.length - 3] == 'send') {
      return _watchSend(request, segments.last);
    }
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

    final txid = Zone.current[_txidKey] as String?;
    if (txid != null && UploadProgress._cancelled.contains(txid)) {
      return Future.value(_cancelledResponse(request));
    }
    report(0);
    return _send(request, body, report, txid);
  }

  /// What a cancelled upload answers: a Matrix error, so the SDK gives up.
  static http.StreamedResponse _cancelledResponse(http.BaseRequest request) =>
      http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode({
              'errcode': cancelledUploadErrcode,
              'error': 'The upload was cancelled.',
            }),
          ),
        ),
        400,
        headers: {'content-type': 'application/json'},
        request: request,
      );

  /// Sends a message event, remembering why the server refused it.
  Future<http.StreamedResponse> _watchSend(
    http.BaseRequest request,
    String txid,
  ) async {
    final response = await _inner.send(request);
    if (response.statusCode < 400) {
      UploadProgress._sendErrors.remove(txid);
      return response;
    }
    final bytes = await response.stream.toBytes();
    Object error = response.statusCode;
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is Map<String, Object?> && json['errcode'] is String) {
        error = MatrixException.fromJson(json);
      }
    } catch (_) {}
    UploadProgress._sendErrors[txid] = error;
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      headers: response.headers,
      request: response.request,
      reasonPhrase: response.reasonPhrase,
    );
  }

  Future<http.StreamedResponse> _send(
    http.Request request,
    Uint8List body,
    void Function(int) report,
    String? txid,
  ) async {
    final http.StreamedResponse response;
    try {
      response = await sendWithProgress(
        _inner,
        request,
        body,
        report,
        abortTrigger: txid == null
            ? null
            : UploadProgress._aborts[txid]?.future,
      );
    } catch (_) {
      if (txid != null && UploadProgress._cancelled.contains(txid)) {
        return _cancelledResponse(request);
      }
      rethrow;
    }
    if (txid != null && UploadProgress._cancelled.contains(txid)) {
      // Finished just as it was cancelled: still take it out.
      return _cancelledResponse(request);
    }
    if (txid != null) UploadProgress._lastStatus[txid] = response.statusCode;
    if (response.statusCode != 413) return response;
    // A reverse proxy in front of the homeserver (nginx's
    // client_max_body_size, say) answers 413 with an HTML page. The SDK
    // can't read that, so it keeps uploading the whole file again for a
    // minute. Answer with the Matrix error instead so it stops at once.
    final text = await response.stream.bytesToString();
    if (text.contains('"errcode"')) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(text)),
        413,
        headers: response.headers,
        request: response.request,
      );
    }
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode({
            'errcode': 'M_TOO_LARGE',
            'error': 'The server refused the upload as too large (HTTP 413).',
          }),
        ),
      ),
      413,
      headers: {'content-type': 'application/json'},
      request: response.request,
    );
  }

  @override
  void close() => _inner.close();
}
