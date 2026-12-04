import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

import 'notification_prefs.dart';

/// Shows and clears system notifications on every platform: Android, iOS
/// and Windows through the OS, web through the browser Notifications API.
///
/// One notification per room (the id is derived from the room id), so a new
/// message replaces the previous one and reading the room clears it.
class LocalNotifier {
  final NotificationPrefs prefs;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// Rooms that currently have a notification up.
  final Set<String> _shown = {};

  LocalNotifier(this.prefs);

  static const _messagesChannel = AndroidNotificationDetails(
    'dampchat_messages',
    'Messages',
    channelDescription: 'New messages, mentions and invites',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.message,
    groupKey: 'dampchat.messages',
  );

  static const _callsChannel = AndroidNotificationDetails(
    'dampchat_calls',
    'Calls',
    channelDescription: 'Incoming calls',
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.call,
  );

  /// Returns the room id of the notification that launched the app, if any.
  Future<String?> init({
    required void Function(String roomId) onOpenRoom,
  }) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          // Asked from Settings instead, so the prompt has context.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        windows: WindowsInitializationSettings(
          appName: 'dampchat',
          appUserModelId: 'Dampchat.Dampchat',
          guid: '9b9a8efd-09e4-4aa7-84a5-4cfe51801d67',
        ),
        web: WebInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: (response) {
        final roomId = response.payload;
        if (roomId != null && roomId.isNotEmpty) onOpenRoom(roomId);
      },
    );

    // Remember notifications a background push left up, so reading the
    // room in the app clears them.
    try {
      final active = await _plugin.getActiveNotifications();
      for (final n in active) {
        final roomId = n.payload;
        if (roomId != null && roomId.isNotEmpty) _shown.add(roomId);
      }
    } catch (_) {
      // Not supported on this platform.
    }

    if (kIsWeb) return null;
    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        final roomId = launch!.notificationResponse?.payload;
        if (roomId != null && roomId.isNotEmpty) return roomId;
      }
    } catch (_) {}
    return null;
  }

  /// Whether the OS/browser lets us show notifications. Null if unknown.
  Future<bool?> hasPermission() async {
    if (kIsWeb) {
      final web = _plugin
          .resolvePlatformSpecificImplementation<
            WebFlutterLocalNotificationsPlugin
          >();
      return web?.permissionStatus == WebNotificationPermission.granted;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
      case TargetPlatform.iOS:
        final ios = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return ios?.isEnabled;
      default:
        return true;
    }
  }

  /// Asks for permission. On web this must run from a button press.
  Future<bool> requestPermission() async {
    try {
      if (kIsWeb) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  WebFlutterLocalNotificationsPlugin
                >()
                ?.requestNotificationsPermission() ??
            false;
      }
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
                  ?.requestNotificationsPermission() ??
              false;
        case TargetPlatform.iOS:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    IOSFlutterLocalNotificationsPlugin
                  >()
                  ?.requestPermissions(alert: true, badge: true, sound: true) ??
              false;
        default:
          return true;
      }
    } catch (e) {
      Logs().w('Notification permission request failed', e);
      return false;
    }
  }

  static int _idFor(String roomId) => roomId.hashCode & 0x7fffffff;

  /// Shows (or replaces) the notification for [event]'s room.
  Future<void> showForEvent(Event event) async {
    if (!prefs.showOnDevice) return;
    final room = event.room;
    final roomName = room.getLocalizedDisplayname();
    final senderName = event.senderFromMemoryOrFallback.calcDisplayname();
    final isInvite =
        event.type == EventTypes.RoomMember &&
        event.stateKey == room.client.userID;
    final isCall =
        event.type == EventTypes.CallInvite ||
        event.type.contains('call.notify') ||
        event.type.contains('rtc.notification');

    String body;
    if (isInvite) {
      body = '$senderName invited you';
    } else if (isCall) {
      body = '$senderName is calling';
    } else if (!prefs.showPreview) {
      body = 'New message';
    } else if (event.type == EventTypes.Encrypted) {
      body = 'Encrypted message';
    } else {
      body = event.calcLocalizedBody(
        const MatrixDefaultLocalizations(),
        hideReply: true,
        hideEdit: true,
        plaintextBody: true,
        removeMarkdown: true,
      );
      if (!room.isDirectChat) body = '$senderName: $body';
    }

    final title = isInvite ? 'Invitation' : roomName;
    final android = isCall ? _callsChannel : _messagesChannel;
    await _plugin.show(
      id: _idFor(room.id),
      title: isInvite ? '$title · $roomName' : title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          android.channelId,
          android.channelName,
          channelDescription: android.channelDescription,
          importance: android.importance,
          priority: android.priority,
          category: android.category,
          groupKey: android.groupKey,
          styleInformation: BigTextStyleInformation(body),
          when: event.originServerTs.millisecondsSinceEpoch,
        ),
        iOS: DarwinNotificationDetails(threadIdentifier: room.id),
        web: const WebNotificationDetails(),
      ),
      payload: room.id,
    );
    _shown.add(room.id);
  }

  /// Clears the notification for [roomId], if one is up.
  Future<void> clearRoom(String roomId) async {
    if (!_shown.remove(roomId)) return;
    try {
      await _plugin.cancel(id: _idFor(roomId));
    } catch (_) {}
  }

  Iterable<String> get shownRooms => List.of(_shown);

  Future<void> clearAll() async {
    _shown.clear();
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
