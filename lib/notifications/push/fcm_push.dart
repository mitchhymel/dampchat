import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

import '../../matrix/client_setup.dart';
import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'ios_push_bridge.dart';
import 'push_handler.dart';
import 'pushers.dart';

/// Matrix push gateway (Sygnal) that holds dampchat's Firebase/APNs
/// credentials. Set at build time:
///   flutter run --dart-define=PUSH_GATEWAY_URL=https://push.example.com/_matrix/push/v1/notify
/// Empty means Firebase push is off. See docs/push-notifications.md.
const pushGatewayUrl = String.fromEnvironment('PUSH_GATEWAY_URL');

/// Firebase Cloud Messaging on Android. On iOS Firebase only hands out the
/// APNs token, and the pusher sends straight to APNs (see [enable]).
/// Firebase is configured by `android/app/google-services.json` and
/// `ios/Runner/GoogleService-Info.plist`; without them, or without
/// [pushGatewayUrl], this stays unavailable and the app works without it.
class FcmPush {
  final Client client;
  final NotificationPrefs prefs;
  final LocalNotifier notifier;
  final bool Function() isForeground;

  /// Why Firebase push can't be used here, or null if it can.
  String? unavailableReason = 'Not started';

  String? _token;

  FcmPush(this.client, this.prefs, this.notifier, this.isForeground);

  bool get available => unavailableReason == null;

  Future<void> init({required bool background}) async {
    if (pushGatewayUrl.isEmpty) {
      unavailableReason = 'No push gateway configured in this build';
      return;
    }
    if (!await _initFirebase()) {
      unavailableReason = 'Firebase is not configured in this build';
      return;
    }
    unavailableReason = null;
    if (background) return;
    FirebaseMessaging.onBackgroundMessage(fcmBackgroundHandler);
    _listenForForwardedPushes();
    // Messages while dampchat is running in the background (iOS delivers
    // them here too). In the foreground, sync already notifies.
    FirebaseMessaging.onMessage.listen((message) {
      if (isForeground()) return;
      _handle(client, notifier, message.data);
    });
    // iOS registers its APNs token instead (see enable()).
    if (Platform.isIOS) return;
    // FCM registration tokens, not the newer installation-id API: Sygnal's
    // FCM pushkin sends to tokens.
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      if (_token != null) _registerPusher(token);
    });
  }

  /// While dampchat is open but not on screen, Android still hands pushes
  /// to the background isolate ([fcmBackgroundHandler]). It passes them
  /// here, so the app's own client handles them: a second client on the
  /// same database and encryption keys could fight with this one, and two
  /// isolates adding to the same notification would lose messages.
  void _listenForForwardedPushes() {
    if (!Platform.isAndroid) return;
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(_appPortName);
    IsolateNameServer.registerPortWithName(port.sendPort, _appPortName);
    port.listen((message) {
      if (message is! List || message.length != 2) return;
      final [reply, data] = message;
      if (reply is! SendPort || data is! Map) return;
      reply.send(true);
      if (isForeground()) return;
      _handle(client, notifier, Map<String, dynamic>.from(data));
    });
  }

  /// Gets a token and registers it with the homeserver.
  Future<void> enable() async {
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (Platform.isIOS) {
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        throw StateError(
          'Notifications are turned off for dampchat in iOS Settings',
        );
      }
      final apnsToken = await _waitForApnsToken(messaging);
      if (apnsToken == null) {
        throw StateError(
          'No Apple push token. Push needs a real device and a build '
          'signed with the Push Notifications capability',
        );
      }
      // Sygnal sends straight to Apple: unlike Firebase, that lets pushes
      // that only update the badge stay silent, while message pushes go
      // through the notification service extension. It fetches the event
      // with these credentials.
      await IosPushBridge.setCredentials(
        client,
        showPreview: prefs.showPreview,
      );
      await setPusher(
        client,
        prefs,
        appId: apnsAppId,
        pushkey: apnsToken,
        gateway: pushGatewayUrl,
        data: apnsPusherData,
      );
      _token = apnsToken;
      return;
    }
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    if (token == null) throw StateError('Firebase returned no push token');
    await _registerPusher(token);
  }

  Future<void> _registerPusher(String token) async {
    await setPusher(
      client,
      prefs,
      appId: fcmAppId,
      pushkey: token,
      gateway: pushGatewayUrl,
    );
    _token = token;
  }

  /// Stops Firebase push: removes its pusher (if that is the one this device
  /// has) and drops the token.
  Future<void> disable() async {
    _token = null;
    if (prefs.pushAppId == fcmAppId || prefs.pushAppId == apnsAppId) {
      await removePusher(client, prefs);
    }
    await IosPushBridge.clearCredentials();
    if (available) {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken().catchError((_) {});
    }
  }
}

/// On iOS the APNs token (hex) arrives a moment after registering.
Future<String?> _waitForApnsToken(FirebaseMessaging messaging) async {
  for (var i = 0; i < 20; i++) {
    final token = await messaging.getAPNSToken();
    if (token != null && token.isNotEmpty) return token;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return null;
}

Future<bool> _initFirebase() async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    return true;
  } catch (e) {
    Logs().i('Firebase not available: $e');
    return false;
  }
}

Future<void> _handle(
  Client client,
  LocalNotifier notifier,
  Map<String, dynamic> data,
) async {
  try {
    await handlePushNotification(
      client,
      notifier,
      PushNotification.fromJson(Map<String, Object?>.from(data)),
    );
  } catch (e, s) {
    Logs().w('Could not handle Firebase push', e, s);
  }
}

/// Name of the port the running app listens on for pushes the background
/// isolate passes along.
const _appPortName = 'dampchat.fcm.app';

/// Hands [data] to the running app, if there is one. False when the app
/// isn't running (or didn't answer), so the push is handled here.
Future<bool> _forwardToApp(Map<String, dynamic> data) async {
  final app = IsolateNameServer.lookupPortByName(_appPortName);
  if (app == null) return false;
  final reply = ReceivePort();
  try {
    app.send([reply.sendPort, data]);
    // An app isolate that has gone away leaves its name behind, and sends
    // to it go nowhere, so wait for an answer.
    final answer = await reply.first.timeout(
      const Duration(seconds: 2),
      onTimeout: () => false,
    );
    return answer == true;
  } catch (_) {
    return false;
  } finally {
    reply.close();
  }
}

/// The background isolate's session, opened by the first of a burst of
/// pushes and shared by the rest. Null result: not signed in or
/// notifications are off.
Future<(Client, LocalNotifier)?>? _backgroundSession;

/// Pushes the background isolate is working on.
int _backgroundPushes = 0;

Future<(Client, LocalNotifier)?> _openBackgroundSession() async {
  await _initFirebase();
  final client = await createMatrixClient();
  client.backgroundSync = false;
  await client.init(waitForFirstSync: false);
  if (!client.isLogged()) return null;
  final prefs = NotificationPrefs();
  await prefs.load();
  if (!prefs.showOnDevice) return null;
  final notifier = LocalNotifier(prefs);
  await notifier.init(onOpenRoom: (_) {});
  return (client, notifier);
}

/// Runs in its own isolate when a push arrives while dampchat is in the
/// background or closed: open the stored session, fetch, decrypt, notify.
///
/// When the phone wakes from doze, Android hands over all the pushes it
/// held back at once, and Firebase runs this for each of them side by side
/// in the same isolate. They share one session (each opening its own
/// database client and keys raced with the others) and
/// [handlePushNotification] takes them one at a time, so every message
/// lands in the room's notification. Once the burst is done the session is
/// let go: the isolate can live on, and the app may have moved the keys on
/// by the next push.
@pragma('vm:entry-point')
Future<void> fcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (await _forwardToApp(message.data)) return;
  _backgroundPushes++;
  final pending = _backgroundSession ??= _openBackgroundSession();
  (Client, LocalNotifier)? session;
  try {
    session = await pending;
    if (session != null) {
      final (client, notifier) = session;
      await _handle(client, notifier, message.data);
    }
  } catch (e, s) {
    Logs().w('Could not open the session for a push', e, s);
  } finally {
    _backgroundPushes--;
    if (_backgroundPushes == 0 && identical(_backgroundSession, pending)) {
      _backgroundSession = null;
      // The database stays open: sqflite shares one connection per file
      // in the process, and the app may be using it.
      await session?.$1.dispose(closeDatabase: false).catchError((_) {});
    }
  }
}
