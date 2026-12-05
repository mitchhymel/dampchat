import 'dart:convert';

import 'package:matrix/matrix.dart';

import 'rtc_membership.dart';

/// Optional build-time call backend, used only when the user's homeserver
/// advertises none (e.g. a self-hosted homeserver without Element Call).
/// Pass the lk-jwt-service URL with `--dart-define=LIVEKIT_SERVICE_URL=...`.
const _fallbackServiceUrl = String.fromEnvironment('LIVEKIT_SERVICE_URL');

final _fociCache = <String, Future<List<LivekitFocus>>>{};

/// The LiveKit backends the user's homeserver offers for calls (MSC4143):
/// the `/rtc/transports` endpoint when the server has it, else the
/// `org.matrix.msc4143.rtc_foci` list in `.well-known/matrix/client`.
Future<List<LivekitFocus>> ownFoci(Client client) =>
    _fociCache[client.userID ?? ''] ??= _discoverFoci(client).then(
      (foci) {
        // Try again next time if nothing was found (e.g. offline).
        if (foci.isEmpty) _fociCache.remove(client.userID ?? '');
        return foci;
      },
      onError: (Object e) {
        _fociCache.remove(client.userID ?? '');
        throw e;
      },
    );

Future<List<LivekitFocus>> _discoverFoci(Client client) async {
  final foci = <LivekitFocus>[];
  void addAll(Object? list) {
    if (list is! List) return;
    for (final item in list) {
      final focus = LivekitFocus.fromJson(item);
      if (focus != null && !foci.contains(focus)) foci.add(focus);
    }
  }

  for (final path in const [
    '/client/v1/rtc/transports',
    '/client/unstable/org.matrix.msc4143/rtc/transports',
  ]) {
    try {
      final response = await client.request(RequestType.GET, path);
      addAll(response['rtc_transports']);
      if (foci.isNotEmpty) return foci;
    } catch (_) {
      // Not supported by this server; fall through to .well-known.
    }
  }

  try {
    final wellKnown = await client.getWellknown();
    addAll(wellKnown.additionalProperties[rtcFociWellKnownKey]);
  } catch (e) {
    Logs().w('[Call] Could not read .well-known for call backends', e);
  }

  if (foci.isEmpty && _fallbackServiceUrl.isNotEmpty) {
    foci.add(LivekitFocus(_fallbackServiceUrl));
  }
  return foci;
}

/// A LiveKit server URL and access token for one room.
class SfuAccess {
  final String url;
  final String jwt;
  const SfuAccess(this.url, this.jwt);
}

/// Asks [focus]'s lk-jwt-service for a LiveKit token, proving who we are
/// with a Matrix OpenID token. The LiveKit identity in the token is
/// `@user:server:DEVICE`, which Element Call maps back to our membership.
Future<SfuAccess> fetchSfuAccess(
  Client client,
  Room room,
  LivekitFocus focus,
) async {
  final openId = await client.requestOpenIdToken(client.userID!, {});
  final response = await client.httpClient.post(
    Uri.parse('${focus.serviceUrl}/sfu/get'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({
      'room': room.id,
      'openid_token': openId.toJson(),
      'device_id': client.deviceID,
    }),
  );
  if (response.statusCode != 200) {
    var message = 'HTTP ${response.statusCode}';
    try {
      final json = jsonDecode(response.body);
      if (json is Map && json['error'] is String) message = json['error'];
    } catch (_) {}
    throw CallBackendException('The call server refused to connect: $message');
  }
  final json = jsonDecode(response.body) as Map<String, Object?>;
  final url = json['url'];
  final jwt = json['jwt'];
  if (url is! String || jwt is! String) {
    throw const CallBackendException('The call server sent a bad response');
  }
  return SfuAccess(url, jwt);
}

class CallBackendException implements Exception {
  final String message;
  const CallBackendException(this.message);
  @override
  String toString() => message;
}

/// MSC4140 delayed events: the server sends our "left the call" state event
/// by itself if we stop refreshing it (crash, lost network), so nobody sees
/// a ghost participant.
class DelayedLeave {
  final Client client;
  final Room room;
  final String stateKey;
  final Duration delay;
  String? _delayId;

  DelayedLeave(this.client, this.room, this.stateKey, this.delay);

  static const _prefix = '/client/unstable/org.matrix.msc4140';

  bool get scheduled => _delayId != null;

  /// Schedules the leave. Returns false if the server can't do delayed
  /// events (the caller then leaves by hand only).
  Future<bool> schedule() async {
    final txn = client.generateUniqueTransactionId();
    final roomId = Uri.encodeComponent(room.id);
    final type = Uri.encodeComponent(callMemberType);
    try {
      final response = await client.request(
        RequestType.PUT,
        '$_prefix/rooms/$roomId/delayed_event/$type/$txn',
        data: {
          'delay_ms': delay.inMilliseconds,
          'state_key': stateKey,
          'content': <String, Object?>{},
        },
      );
      _delayId = response['delay_id'] as String?;
      return _delayId != null;
    } on MatrixException catch (e) {
      if (e.errcode != 'M_UNRECOGNIZED' && e.response?.statusCode != 404) {
        Logs().w('[Call] Delayed leave refused', e);
        return false;
      }
    } catch (e) {
      Logs().w('[Call] Delayed leave failed', e);
      return false;
    }
    // Older MSC4140 servers: a query parameter on the normal state endpoint.
    try {
      final key = Uri.encodeComponent(stateKey);
      final response = await client.request(
        RequestType.PUT,
        '/client/v3/rooms/$roomId/state/$type/$key',
        data: <String, Object?>{},
        query: {'org.matrix.msc4140.delay': '${delay.inMilliseconds}'},
      );
      _delayId = response['delay_id'] as String?;
      return _delayId != null;
    } catch (e) {
      Logs().w('[Call] Server has no delayed events', e);
      return false;
    }
  }

  /// Pushes the leave back by [delay]. Returns false if it's gone (already
  /// sent or cancelled), so the caller can schedule a new one.
  Future<bool> restart() => _update('restart');

  /// Sends the leave right now.
  Future<bool> sendNow() => _update('send');

  Future<bool> cancel() => _update('cancel');

  Future<bool> _update(String action) async {
    final id = _delayId;
    if (id == null) return false;
    final path = '$_prefix/delayed_events/${Uri.encodeComponent(id)}';
    try {
      try {
        await client.request(RequestType.POST, '$path/$action', data: {});
      } on MatrixException catch (e) {
        // Older servers take the action in the body instead of the path.
        if (e.errcode != 'M_UNRECOGNIZED') rethrow;
        await client.request(RequestType.POST, path, data: {'action': action});
      }
      if (action != 'restart') _delayId = null;
      return true;
    } on MatrixException catch (e) {
      if (e.errcode == 'M_NOT_FOUND') _delayId = null;
      return false;
    } catch (_) {
      return false;
    }
  }
}
