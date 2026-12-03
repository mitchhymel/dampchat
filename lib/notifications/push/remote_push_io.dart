import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
import 'package:unifiedpush_platform_interface/data/push_endpoint.dart';
import 'package:unifiedpush_platform_interface/data/push_message.dart';
import 'package:unifiedpush_platform_interface/unifiedpush_platform_interface.dart';

import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'remote_push.dart';

RemotePush createRemotePush({
  required Client client,
  required NotificationPrefs prefs,
  required LocalNotifier notifier,
  required bool Function() isForeground,
}) => Platform.isAndroid
    ? _UnifiedPush(client, prefs, notifier, isForeground)
    : _NoRemotePush();

class _NoRemotePush extends RemotePush {
  _NoRemotePush() : super.base();
}

/// Our UnifiedPush registration instance (we only have one account).
const _instance = 'default';

// We talk to unifiedpush_android through the platform interface instead of
// the `unifiedpush` package: that one also pulls in its Linux backend, whose
// webcrypto dependency needs the NASM assembler to build on Windows.
UnifiedPushPlatform get _up => UnifiedPushPlatform.instance;

/// Matrix push gateway run by the UnifiedPush project, used when the
/// distributor's own server isn't a Matrix gateway.
const _fallbackGateway =
    'https://matrix.gateway.unifiedpush.org/_matrix/push/v1/notify';

/// Identifies dampchat's pushers on the homeserver.
const _appId = 'com.dampchat.dampchat.up';

class _UnifiedPush extends RemotePush {
  final Client client;
  final NotificationPrefs prefs;
  final LocalNotifier notifier;
  final bool Function() isForeground;

  String? _distributor;
  String? _error;

  _UnifiedPush(this.client, this.prefs, this.notifier, this.isForeground)
    : super.base();

  @override
  bool get isSupported => true;

  @override
  String? get distributor => _distributor;

  @override
  String? get error => _error;

  void _setError(String? error) {
    _error = error;
    notifyListeners();
  }

  @override
  Future<void> init({required bool background}) async {
    await _up.initializeCallback(
      onNewEndpoint: (endpoint, _) => _onNewEndpoint(endpoint),
      onRegistrationFailed: (reason, _) =>
          _setError('Push registration failed (${reason.name})'),
      onUnregistered: (_) => _onUnregistered(),
      onMessage: (message, _) => _onMessage(message),
    );
    _distributor = await _up.getDistributor();
    notifyListeners();
    // The UnifiedPush spec asks apps to register again on every start.
    if (!background && prefs.showOnDevice) await enable();
  }

  @override
  Future<List<String>> listDistributors() => _up.getDistributors(const []);

  @override
  Future<void> useDistributor(String distributor) async {
    await _up.saveDistributor(distributor);
    _distributor = distributor;
    notifyListeners();
    await _register();
  }

  @override
  Future<void> enable() async {
    try {
      if (_distributor == null &&
          !await _up.tryUseCurrentOrDefaultDistributor()) {
        _setError(null);
        return; // Nothing installed: Settings offers the choice.
      }
      _distributor = await _up.getDistributor();
      notifyListeners();
      await _register();
    } catch (e, s) {
      Logs().w('UnifiedPush registration failed', e, s);
      _setError('$e');
    }
  }

  Future<void> _register() => _up.register(_instance, const [], null, null);

  @override
  Future<void> disable() async {
    try {
      await _up.unregister(_instance);
    } catch (_) {}
    await _removePusher();
    _distributor = null;
    notifyListeners();
  }

  Future<void> _onNewEndpoint(PushEndpoint endpoint) async {
    if (!client.isLogged()) return;
    final url = endpoint.url;
    try {
      final gateway = await _discoverGateway(url);
      final old = prefs.pushEndpoint;
      if (old != null && old != url) {
        await client
            .deletePusher(PusherId(appId: _appId, pushkey: old))
            .catchError((_) {});
      }
      await client.postPusher(
        Pusher(
          appId: _appId,
          pushkey: url,
          appDisplayName: 'dampchat',
          deviceDisplayName: client.deviceName ?? 'dampchat',
          kind: 'http',
          lang: 'en',
          data: PusherData(
            url: Uri.parse(gateway),
            // Only ids go through the gateway; the message itself is
            // fetched and decrypted on the device.
            format: 'event_id_only',
          ),
        ),
        append: false,
      );
      await prefs.setPushTarget(endpoint: url, gateway: gateway);
      _setError(null);
    } catch (e, s) {
      Logs().w('Could not register pusher', e, s);
      _setError('Could not register with your homeserver: $e');
    }
  }

  Future<void> _onUnregistered() async {
    await _removePusher();
    _distributor = null;
    notifyListeners();
  }

  Future<void> _removePusher() async {
    final old = prefs.pushEndpoint;
    if (old != null && client.isLogged()) {
      try {
        await client.deletePusher(PusherId(appId: _appId, pushkey: old));
      } catch (e) {
        Logs().w('Could not remove pusher', e);
      }
    }
    await prefs.setPushTarget();
  }

  /// UnifiedPush servers that are Matrix gateways themselves (ntfy is one)
  /// answer `{"unifiedpush": {"gateway": "matrix"}}` on this path.
  Future<String> _discoverGateway(String endpoint) async {
    try {
      final e = Uri.parse(endpoint);
      final gateway = Uri(
        scheme: e.scheme,
        host: e.host,
        port: e.hasPort ? e.port : null,
        path: '/_matrix/push/v1/notify',
      );
      final gatewayUrl = gateway.toString();
      final resp = await http.get(gateway).timeout(const Duration(seconds: 10));
      final json = jsonDecode(resp.body);
      if (json is Map &&
          json['unifiedpush'] is Map &&
          json['unifiedpush']['gateway'] == 'matrix') {
        return gatewayUrl;
      }
    } catch (_) {}
    return _fallbackGateway;
  }

  Future<void> _onMessage(PushMessage message) async {
    // While the app is open, sync already shows notifications.
    if (isForeground()) return;
    try {
      final json = jsonDecode(utf8.decode(message.content));
      final data = json is Map ? json['notification'] : null;
      if (data is! Map) return;
      final notification = PushNotification.fromJson(
        Map<String, Object?>.from(data),
      );
      final roomId = notification.roomId;
      if (notification.eventId == null) {
        // Count-only push: the room was read elsewhere.
        if (roomId != null && (notification.counts?.unread ?? 0) == 0) {
          await notifier.clearRoom(roomId);
        }
        return;
      }
      final event = await client.getEventByPushNotification(notification);
      if (event == null || event.senderId == client.userID) return;
      // The server can't see inside encrypted events, so it pushes every
      // one of them. Now that it's decrypted, check the push rules again
      // (e.g. "mentions only" rooms, keyword rules).
      if (event.type != EventTypes.Encrypted &&
          !client.pushruleEvaluator.match(event).notify) {
        return;
      }
      await notifier.showForEvent(event);
    } catch (e, s) {
      Logs().w('Could not handle push message', e, s);
    }
  }
}
