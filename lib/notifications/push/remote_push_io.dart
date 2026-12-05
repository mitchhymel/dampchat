import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
import 'package:unifiedpush_platform_interface/data/push_endpoint.dart';
import 'package:unifiedpush_platform_interface/data/push_message.dart';
import 'package:unifiedpush_platform_interface/unifiedpush_platform_interface.dart';

import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'fcm_push.dart';
import 'push_handler.dart';
import 'pushers.dart';
import 'remote_push.dart';

RemotePush createRemotePush({
  required Client client,
  required NotificationPrefs prefs,
  required LocalNotifier notifier,
  required bool Function() isForeground,
}) {
  final fcm = FcmPush(client, prefs, notifier, isForeground);
  if (Platform.isAndroid) {
    return _AndroidPush(client, prefs, notifier, isForeground, fcm);
  }
  if (Platform.isIOS) return _FirebaseOnlyPush(fcm);
  return _NoRemotePush();
}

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
/// distributor's own server isn't a Matrix gateway (e.g. Sunup, whose
/// Mozilla push server isn't).
const _fallbackGateway =
    'https://matrix.gateway.unifiedpush.org/_matrix/push/v1/notify';

/// Android: the user picks Firebase or UnifiedPush (and which distributor
/// app) in Settings. Until they do, UnifiedPush is used when a distributor
/// is installed, otherwise Firebase if this build has it.
class _AndroidPush extends RemotePush {
  final Client client;
  final NotificationPrefs prefs;
  final LocalNotifier notifier;
  final bool Function() isForeground;
  final FcmPush fcm;

  PushProvider? _provider;
  String? _distributor;
  String? _error;

  /// Runs provider changes one after another, so a quick double switch
  /// can't leave two pushers behind.
  Future<void> _queue = Future.value();

  /// We unregister from distributors ourselves when switching; their
  /// "unregistered" replies arrive later and must not remove the new pusher.
  DateTime? _ignoreUnregisteredUntil;

  _AndroidPush(
    this.client,
    this.prefs,
    this.notifier,
    this.isForeground,
    this.fcm,
  ) : super.base();

  @override
  bool get isSupported => true;

  @override
  bool get canChooseProvider => true;

  @override
  PushProvider? get provider => _provider;

  @override
  String? get distributor =>
      _provider == PushProvider.unifiedPush ? _distributor : null;

  @override
  String? get firebaseUnavailableReason => fcm.unavailableReason;

  @override
  String? get error => _error;

  void _setError(String? error) {
    _error = error;
    notifyListeners();
  }

  Future<void> _serial(Future<void> Function() step) {
    final next = _queue.then((_) => step());
    _queue = next.catchError((_) {});
    return next;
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
    await fcm.init(background: background);
    _provider = PushProvider.fromId(prefs.pushProvider) ?? _legacyProvider();
    _distributor = await _up.getDistributor();
    notifyListeners();
    // The UnifiedPush spec asks apps to register again on every start.
    // Before sign-in there is no homeserver to register with; the
    // notification service calls enable() again once the user logs in.
    if (!background && prefs.showOnDevice && client.isLogged()) {
      await enable();
    }
  }

  /// Installs from before the provider was stored: keep what they had.
  PushProvider? _legacyProvider() {
    final key = prefs.pushEndpoint;
    if (key == null) return null;
    return key.startsWith('http')
        ? PushProvider.unifiedPush
        : PushProvider.firebase;
  }

  @override
  Future<List<String>> listDistributors() => _up.getDistributors(const []);

  @override
  Future<void> useFirebase() => _serial(() async {
    await _setProvider(PushProvider.firebase);
    await _unregisterUnifiedPush();
    await removePusher(client, prefs);
    if (prefs.showOnDevice) await _startFirebase();
  });

  @override
  Future<void> useUnifiedPush(String distributor) => _serial(() async {
    final wasUnifiedPush = _provider == PushProvider.unifiedPush;
    await _setProvider(PushProvider.unifiedPush);
    await fcm.disable().catchError((_) {});
    if (wasUnifiedPush && _distributor != distributor) {
      // Leave the old distributor so it stops holding our registration.
      await _unregisterUnifiedPush();
    }
    if (_distributor != distributor) await removePusher(client, prefs);
    await _up.saveDistributor(distributor);
    _distributor = distributor;
    _setError(null);
    if (prefs.showOnDevice) await _registerUnifiedPush();
  });

  Future<void> _setProvider(PushProvider provider) async {
    _provider = provider;
    notifyListeners();
    await prefs.setPushProvider(provider.id);
  }

  @override
  Future<void> enable() => _serial(() async {
    if (!client.isLogged()) return;
    try {
      switch (_provider) {
        case PushProvider.firebase:
          await _startFirebase();
        case PushProvider.unifiedPush:
          if (!await _up.tryUseCurrentOrDefaultDistributor()) {
            final name = _distributor == null
                ? 'Your push distributor'
                : distributorName(_distributor!);
            _setError(
              '$name is not installed anymore. Pick another below or '
              'switch to Firebase.',
            );
            return;
          }
          _distributor = await _up.getDistributor();
          await _registerUnifiedPush();
        case null:
          // Nothing chosen yet: a distributor app the user installed wins,
          // otherwise Firebase if this build has it. Settings explains the
          // rest.
          if (await _up.tryUseCurrentOrDefaultDistributor()) {
            _distributor = await _up.getDistributor();
            await _setProvider(PushProvider.unifiedPush);
            await _registerUnifiedPush();
          } else if (fcm.available) {
            await _setProvider(PushProvider.firebase);
            await _startFirebase();
          }
      }
    } catch (e, s) {
      Logs().w('Push registration failed', e, s);
      _setError('$e');
    }
  });

  Future<void> _startFirebase() async {
    if (!fcm.available) {
      _setError('Firebase: ${fcm.unavailableReason}');
      return;
    }
    try {
      await fcm.enable();
      _setError(null);
    } catch (e, s) {
      Logs().w('Firebase push registration failed', e, s);
      _setError('Could not register for Firebase push: $e');
    }
  }

  Future<void> _registerUnifiedPush() async {
    notifyListeners();
    await _up.register(_instance, const [], null, null);
  }

  Future<void> _unregisterUnifiedPush() async {
    _ignoreUnregisteredUntil = DateTime.now().add(const Duration(seconds: 15));
    await _up.unregister(_instance).catchError((_) {});
  }

  @override
  Future<void> disable() => _serial(() async {
    await _unregisterUnifiedPush();
    await fcm.disable().catchError((_) {});
    await removePusher(client, prefs);
    _setError(null);
  });

  Future<void> _onNewEndpoint(PushEndpoint endpoint) async {
    if (!client.isLogged()) return;
    // A late endpoint from a distributor we already switched away from.
    if (_provider != PushProvider.unifiedPush || !prefs.showOnDevice) return;
    final url = endpoint.url;
    try {
      final gateway = await _discoverGateway(url);
      await setPusher(
        client,
        prefs,
        appId: unifiedPushAppId,
        pushkey: url,
        gateway: gateway,
      );
      _setError(null);
    } catch (e, s) {
      Logs().w('Could not register pusher', e, s);
      _setError('Could not register with your homeserver: $e');
    }
  }

  Future<void> _onUnregistered() async {
    final ignoreUntil = _ignoreUnregisteredUntil;
    if (ignoreUntil != null && DateTime.now().isBefore(ignoreUntil)) return;
    // The distributor dropped us (e.g. it was uninstalled or the user
    // removed dampchat in it).
    if (prefs.pushAppId == unifiedPushAppId) {
      await removePusher(client, prefs);
    }
    if (_provider == PushProvider.unifiedPush) {
      _setError(
        '${distributorName(_distributor ?? 'The distributor')} stopped '
        'delivering pushes. Pick a distributor below to register again.',
      );
    }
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
      await handlePushNotification(
        client,
        notifier,
        PushNotification.fromJson(Map<String, Object?>.from(data)),
      );
    } catch (e, s) {
      Logs().w('Could not handle push message', e, s);
    }
  }
}

/// iOS: Firebase only (APNs behind it).
class _FirebaseOnlyPush extends RemotePush {
  final FcmPush fcm;
  String? _error;
  bool _registered = false;

  _FirebaseOnlyPush(this.fcm) : super.base();

  @override
  bool get isSupported => true;

  @override
  PushProvider? get provider => _registered ? PushProvider.firebase : null;

  @override
  String? get firebaseUnavailableReason => fcm.unavailableReason;

  @override
  String? get error => _error ?? fcm.unavailableReason;

  @override
  Future<void> init({required bool background}) async {
    await fcm.init(background: background);
    notifyListeners();
    if (!background && fcm.prefs.showOnDevice) await enable();
  }

  @override
  Future<void> enable() async {
    if (!fcm.available) return;
    // Not signed in yet: the notification service calls enable() again
    // after login.
    if (!fcm.client.isLogged()) return;
    try {
      await fcm.enable();
      _registered = true;
      _error = null;
    } catch (e) {
      _error = '$e';
    }
    notifyListeners();
  }

  @override
  Future<void> disable() async {
    await fcm.disable().catchError((_) {});
    _registered = false;
    notifyListeners();
  }
}
