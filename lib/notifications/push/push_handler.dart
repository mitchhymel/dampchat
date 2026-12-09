import 'package:matrix/matrix.dart';

import '../local_notifier.dart';

/// Pushes waiting to be handled in this isolate, one at a time.
Future<void> _queue = Future.value();

/// Turns one push from the homeserver (via UnifiedPush or Firebase) into a
/// notification: fetch the event, decrypt it on the device, re-check the
/// push rules, show it. Pushes carry only ids (`event_id_only`), so no
/// message content ever passes through a push service.
///
/// Pushes are handled one after another, never side by side. Android
/// delivers the pushes it held back while the phone was dozing all at once,
/// and handled together they would each start the room's notification from
/// the same state, so the room ended up showing only one of the messages.
Future<void> handlePushNotification(
  Client client,
  LocalNotifier notifier,
  PushNotification notification,
) {
  final next = _queue.then(
    (_) => _handleOne(client, notifier, notification),
  );
  _queue = next.catchError((_) {});
  return next;
}

Future<void> _handleOne(
  Client client,
  LocalNotifier notifier,
  PushNotification notification,
) async {
  final roomId = notification.roomId;
  if (notification.eventId == null) {
    // Count-only push: the room was read elsewhere.
    final unread =
        notification.counts?.unread ??
        int.tryParse('${notification.additionalProperties['unread']}');
    if (roomId != null && (unread ?? 0) == 0) {
      await notifier.clearRoom(roomId);
    }
    return;
  }
  final event = await client.getEventByPushNotification(notification);
  if (event == null || event.senderId == client.userID) return;
  // The server can't see inside encrypted events, so it pushes every one of
  // them. Now that it's decrypted, check the push rules again (e.g.
  // "mentions only" rooms, keyword rules).
  if (event.type != EventTypes.Encrypted &&
      !client.pushruleEvaluator.match(event).notify) {
    return;
  }
  await notifier.showForEvent(event);
}
