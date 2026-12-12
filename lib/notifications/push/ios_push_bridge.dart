import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

/// The Dart side of dampchat's iOS push handling (ios/Runner/AppDelegate.swift
/// "dampchat/push", and the notification service extension in
/// ios/NotificationService).
///
/// On iOS every push is shown by the extension, even when dampchat isn't
/// running: it fetches the event with the credentials stored here. Once the
/// app runs, its own (decrypted) notifications replace those. Everything is
/// a no-op on other platforms.
class IosPushBridge {
  IosPushBridge._();

  static const _channel = MethodChannel('dampchat/push');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<T?> _call<T>(String method, [Object? args]) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (e) {
      // Not in this isolate (background handlers) or an older build.
      Logs().v('dampchat/push $method failed: $e');
      return null;
    }
  }

  /// Gives the notification service extension what it needs to fetch
  /// pushed events. Call again whenever the access token or the "Show
  /// message text" setting may have changed.
  static Future<void> setCredentials(
    Client client, {
    required bool showPreview,
  }) async {
    final homeserver = client.homeserver;
    final token = client.accessToken;
    final userId = client.userID;
    if (homeserver == null || token == null || userId == null) return;
    await _call<bool>('setCredentials', {
      'homeserver': homeserver.toString(),
      'accessToken': token,
      'userId': userId,
      'showPreview': showPreview,
    });
  }

  /// Also forgets the shared room keys.
  static Future<void> clearCredentials() => _call<void>('clearCredentials');

  /// Hands room keys to the extension so it can decrypt pushed messages:
  /// roomId -> sessionId -> exported inbound session. True when all saved.
  static Future<bool> storeRoomKeys(
    Map<String, Map<String, String>> rooms,
  ) async => await _call<bool>('storeRoomKeys', {'rooms': rooms}) ?? false;

  static Future<void> clearRoomKeys() => _call<void>('clearRoomKeys');

  /// Takes down push notifications the extension showed for [roomId], or
  /// all of them.
  static Future<void> removeDelivered([String? roomId]) =>
      _call<int>('removeDelivered', {'roomId': roomId});

  /// Rooms that have a push notification up.
  static Future<List<String>> deliveredRooms() async =>
      (await _call<List<Object?>>('deliveredRooms'))
          ?.whereType<String>()
          .toList() ??
      const [];

  static Future<void> setBadge(int count) =>
      _call<void>('setBadge', {'count': count});

  /// Calls [onOpenRoom] when the user taps a push notification, including
  /// the one that launched the app.
  static Future<void> listenForTaps(
    void Function(String roomId) onOpenRoom,
  ) async {
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openRoom' && call.arguments is String) {
        onOpenRoom(call.arguments as String);
      }
    });
    final launch = await _call<String>('takeLaunchRoom');
    if (launch != null) onOpenRoom(launch);
  }
}
