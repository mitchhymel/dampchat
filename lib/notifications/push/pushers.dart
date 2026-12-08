import 'dart:io';

import 'package:matrix/matrix.dart';

import '../notification_prefs.dart';

/// App id of dampchat's UnifiedPush pushers on the homeserver.
const unifiedPushAppId = 'com.dampchat.dampchat.up';

/// App id of dampchat's Firebase pushers. Must match the app ids in the
/// Sygnal config.
String get fcmAppId => Platform.isIOS
    ? 'com.dampchat.dampchat.ios'
    : 'com.dampchat.dampchat.android';

/// App id of dampchat's iOS pushers: Sygnal sends straight to Apple (APNs)
/// with the device's APNs token. Must match the Sygnal config.
const apnsAppId = 'com.dampchat.dampchat.ios.apns';

/// Extra pusher data for [apnsAppId]. Sygnal uses `default_payload` as the
/// APNs payload of every message push: mutable-content hands it to the
/// notification service extension (ios/NotificationService), which fetches
/// the event and writes the text; the alert is only the fallback when the
/// extension can't. "dampchat" marks the notification as ours. Pushes that
/// only update the badge don't get it, so they stay silent.
const apnsPusherData = <String, Object?>{
  'default_payload': {
    'dampchat': 1,
    'aps': {
      'mutable-content': 1,
      'sound': 'default',
      'alert': {'title': 'Dampchat', 'body': 'New message'},
    },
  },
};

/// Points this device's pusher on the homeserver at [pushkey], deleting the
/// pusher it had before (from either provider) so the server never keeps
/// waking the device through a provider it switched away from.
Future<void> setPusher(
  Client client,
  NotificationPrefs prefs, {
  required String appId,
  required String pushkey,
  required String gateway,
  Map<String, Object?> data = const {},
}) async {
  if (prefs.pushEndpoint != pushkey || prefs.pushAppId != appId) {
    await removePusher(client, prefs);
  }
  await client.postPusher(
    Pusher(
      appId: appId,
      pushkey: pushkey,
      appDisplayName: 'dampchat',
      deviceDisplayName: client.deviceName ?? 'dampchat',
      kind: 'http',
      lang: 'en',
      data: PusherData(
        url: Uri.parse(gateway),
        // Only ids go through the gateway and push service; the message
        // itself is fetched and decrypted on the device.
        format: 'event_id_only',
        additionalProperties: data,
      ),
    ),
    append: false,
  );
  await prefs.setPushTarget(endpoint: pushkey, gateway: gateway, appId: appId);
}

/// Deletes this device's pusher from the homeserver, if it has one.
Future<void> removePusher(Client client, NotificationPrefs prefs) async {
  final pushkey = prefs.pushEndpoint;
  if (pushkey == null) return;
  // Pushers saved before the app id was stored: UnifiedPush keys are
  // endpoint URLs, Firebase keys are tokens.
  final appId =
      prefs.pushAppId ??
      (pushkey.startsWith('http') ? unifiedPushAppId : fcmAppId);
  if (client.isLogged()) {
    try {
      await client.deletePusher(PusherId(appId: appId, pushkey: pushkey));
    } catch (e) {
      Logs().w('Could not remove pusher', e);
    }
  }
  await prefs.setPushTarget();
}
