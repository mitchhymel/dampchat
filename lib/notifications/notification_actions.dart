import 'dart:convert';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

import '../matrix/client_setup.dart';
import '../messages/mark_unread.dart';
import '../settings/privacy_settings.dart';
import 'notification_history.dart';

/// Action id of the "Mark as read" button on message notifications.
const markReadActionId = 'mark_read';

/// What a notification (or one of its buttons) carries back to the app when
/// it's pressed: the room, the newest event the notification showed and,
/// when that event is a thread reply, the thread's root.
///
/// Encoded as JSON. Notifications from before this format carry just the
/// room id, which [parse] still understands.
class NotificationPayload {
  final String roomId;
  final String? eventId;

  /// The root of the thread [eventId] is in, to open that thread.
  final String? threadRootId;

  /// Set on Windows, where a button's arguments come back instead of the
  /// notification's payload.
  final String? action;

  const NotificationPayload(
    this.roomId, {
    this.eventId,
    this.threadRootId,
    this.action,
  });

  String encode() => jsonEncode({
    'r': roomId,
    'e': ?eventId,
    't': ?threadRootId,
    'a': ?action,
  });

  static NotificationPayload? parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('{')) {
      try {
        final json = jsonDecode(raw);
        if (json is Map && json['r'] is String) {
          return NotificationPayload(
            json['r'] as String,
            eventId: json['e'] is String ? json['e'] as String : null,
            threadRootId: json['t'] is String ? json['t'] as String : null,
            action: json['a'] is String ? json['a'] as String : null,
          );
        }
      } catch (_) {}
      return null;
    }
    return raw.startsWith('!') ? NotificationPayload(raw) : null;
  }

  /// Reads a tap or button press, whichever platform it came from.
  static ({NotificationPayload payload, String? action})? fromResponse(
    NotificationResponse response,
  ) {
    final payload = parse(response.payload);
    if (payload == null) return null;
    var action = payload.action;
    if (action == null &&
        response.notificationResponseType ==
            NotificationResponseType.selectedNotificationAction) {
      action = response.actionId;
    }
    return (payload: payload, action: action);
  }
}

/// Sends read receipts (public or private, per Settings > Privacy) and the
/// fully-read marker for [eventId] in [roomId]: the same as opening the room
/// and reading to the bottom. Falls back to the room's last event.
Future<void> markRoomRead(Client client, String roomId, String? eventId) async {
  final room = client.getRoomById(roomId);
  final id = eventId ?? room?.lastEvent?.eventId;
  if (id == null) return;
  final public = PrivacyPrefs.of(client).readReceipts;
  if (room != null) {
    if (room.markedUnread) await room.markUnread(false);
    await clearUnreadFrom(room);
    await room.setReadMarker(id, mRead: id, public: public);
  } else {
    await client.setReadMarker(
      roomId,
      mFullyRead: id,
      mRead: public ? id : null,
      mReadPrivate: id,
    );
  }
}

/// Runs in its own isolate when a notification button is pressed while the
/// app is in the background or closed (Android always uses this for
/// buttons that don't open the app; iOS when the app isn't running). Opens
/// the stored session and marks the room read.
@pragma('vm:entry-point')
Future<void> notificationActionBackgroundHandler(
  NotificationResponse response,
) async {
  final parsed = NotificationPayload.fromResponse(response);
  if (parsed == null || parsed.action != markReadActionId) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final roomId = parsed.payload.roomId;
  await NotificationHistory().clear(roomId);
  try {
    final client = await createMatrixClient();
    client.backgroundSync = false;
    await client.init(waitForFirstSync: false);
    if (!client.isLogged()) return;
    await markRoomRead(client, roomId, parsed.payload.eventId);
  } catch (e, s) {
    Logs().w('Could not mark room read from notification', e, s);
  }
}
