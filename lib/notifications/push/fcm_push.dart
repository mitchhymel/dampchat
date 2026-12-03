import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

import '../../matrix/client_setup.dart';
import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'push_handler.dart';

/// Matrix push gateway (Sygnal) that holds dampchat's Firebase/APNs
/// credentials. Set at build time:
///   flutter run --dart-define=PUSH_GATEWAY_URL=https://push.example.com/_matrix/push/v1/notify
/// Empty means Firebase push is off. See docs/push-notifications.md.
const pushGatewayUrl = String.fromEnvironment('PUSH_GATEWAY_URL');

/// Must match the app ids in the Sygnal config.
String get fcmAppId => Platform.isIOS
    ? 'com.dampchat.dampchat.ios'
    : 'com.dampchat.dampchat.android';

/// Firebase Cloud Messaging (Android, and iOS via APNs once the Apple side
/// is set up). Firebase is configured by `android/app/google-services.json`
/// and `ios/Runner/GoogleService-Info.plist`; without them, or without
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
    // Messages while dampchat is running in the background (iOS delivers
    // them here too). In the foreground, sync already notifies.
    FirebaseMessaging.onMessage.listen((message) {
      if (isForeground()) return;
      _handle(client, notifier, message.data);
    });
    // FCM registration tokens, not the newer installation-id API: Sygnal's
    // FCM pushkin sends to tokens.
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      if (_token != null) _registerPusher(token);
    });
  }

  /// Gets a token and registers it with the homeserver.
  Future<void> enable() async {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    if (Platform.isIOS && await messaging.getAPNSToken() == null) {
      throw StateError('Apple push is not set up for this build yet');
    }
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    if (token == null) throw StateError('Firebase returned no push token');
    await _registerPusher(token);
  }

  Future<void> _registerPusher(String token) async {
    final old = _token ?? prefs.pushEndpoint;
    if (old != null && old != token) {
      await client
          .deletePusher(PusherId(appId: fcmAppId, pushkey: old))
          .catchError((_) {});
    }
    await client.postPusher(
      Pusher(
        appId: fcmAppId,
        pushkey: token,
        appDisplayName: 'dampchat',
        deviceDisplayName: client.deviceName ?? 'dampchat',
        kind: 'http',
        lang: 'en',
        data: PusherData(
          url: Uri.parse(pushGatewayUrl),
          // Only ids go through Sygnal, Google and Apple; the message is
          // fetched and decrypted on the device.
          format: 'event_id_only',
        ),
      ),
      append: false,
    );
    _token = token;
    await prefs.setPushTarget(endpoint: token, gateway: pushGatewayUrl);
  }

  Future<void> disable() async {
    final token = _token ?? prefs.pushEndpoint;
    _token = null;
    if (token != null && client.isLogged()) {
      await client
          .deletePusher(PusherId(appId: fcmAppId, pushkey: token))
          .catchError((_) {});
    }
    if (available) {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken().catchError((_) {});
    }
  }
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

/// Runs in its own isolate when a push arrives while dampchat is in the
/// background or closed: open the stored session, fetch, decrypt, notify.
@pragma('vm:entry-point')
Future<void> fcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initFirebase();
  final client = await createMatrixClient();
  client.backgroundSync = false;
  await client.init(waitForFirstSync: false);
  if (!client.isLogged()) return;
  final prefs = NotificationPrefs();
  await prefs.load();
  if (!prefs.showOnDevice) return;
  final notifier = LocalNotifier(prefs);
  await notifier.init(onOpenRoom: (_) {});
  await _handle(client, notifier, message.data);
}
