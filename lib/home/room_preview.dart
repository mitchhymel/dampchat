import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// One-line summary of a room's latest event for the room list, e.g.
/// "Sam: see you there" or "You sent an image". Encrypted events show their
/// text once they're decrypted, and a lock note until then.
String roomPreviewText(Room room) {
  if (room.membership == Membership.invite) {
    final invite = room.getState(EventTypes.RoomMember, room.client.userID!);
    final senderId = invite?.senderId;
    if (senderId == null) return 'Invited you';
    final by = room.unsafeGetUserFromMemoryOrFallback(senderId);
    return '${by.calcDisplayname()} invited you';
  }
  final event = room.lastEvent;
  if (event == null) return 'No messages yet';
  if (event.type == EventTypes.Encrypted) {
    return 'Encrypted message';
  }
  if (event.redacted) return 'Message deleted';
  try {
    final text = event.calcLocalizedBody(
      const MatrixDefaultLocalizations(),
      hideReply: true,
      hideEdit: true,
      plaintextBody: true,
      removeMarkdown: true,
    );
    final oneLine = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Name the sender in group rooms, and "You" for your own messages.
    if (event.type != EventTypes.Message && event.type != EventTypes.Sticker) {
      return oneLine;
    }
    if (event.senderId == room.client.userID) return 'You: $oneLine';
    if (room.isDirectChat) return oneLine;
    final sender = event.senderFromMemoryOrFallback.calcDisplayname();
    return '$sender: $oneLine';
  } catch (_) {
    return event.body;
  }
}

/// When a room last had activity, for sorting.
DateTime roomActivityTime(Room room) =>
    room.lastEvent?.originServerTs ?? room.latestEventReceivedTime;

/// Compact list timestamp: time of day today, "Yesterday", the weekday this
/// week, then a short date.
String formatRoomTimestamp(BuildContext context, DateTime time) {
  final local = MaterialLocalizations.of(context);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo <= 0) {
    return local.formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }
  if (daysAgo == 1) return 'Yesterday';
  if (daysAgo < 7) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[time.weekday - 1];
  }
  if (time.year == now.year) return local.formatShortMonthDay(time);
  return local.formatCompactDate(time);
}
