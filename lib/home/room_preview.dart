import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../lists/room_lists.dart';
import '../messages/polls.dart';
import 'reaction_preview.dart';

/// One-line summary of a room's latest event for the room list, e.g.
/// "Sam: see you there", "You sent an image" or "Sam reacted 👍 to
/// "see you there"". [sender] is set when the text is prefixed with who
/// sent it ("Sam", "You"), so the room list can show the name in bold.
class RoomPreview {
  final String? sender;

  /// The text after the sender, or all of it when [emoteMxc] is null.
  final String text;

  /// A custom emoji reaction, shown as a small image between [text] and
  /// [after].
  final String? emoteMxc;

  /// Words for [emoteMxc] (":party:"), for tooltips and copying.
  final String? emoteAlt;
  final String after;

  /// "Sam: hi" for messages, "Sam reacted …" for reactions.
  final bool colon;

  const RoomPreview({
    this.sender,
    required this.text,
    this.emoteMxc,
    this.emoteAlt,
    this.after = '',
    this.colon = true,
  });
}

/// Summary of a room's latest event for the room list. Encrypted events
/// show their text once they're decrypted, and a lock note until then.
RoomPreview roomPreview(Room room) {
  RoomPreview plain(String text) => RoomPreview(text: text);
  if (room.membership == Membership.invite) {
    final invite = room.getState(EventTypes.RoomMember, room.client.userID!);
    final senderId = invite?.senderId;
    if (senderId == null) return plain('Invited you');
    final by = room.unsafeGetUserFromMemoryOrFallback(senderId);
    return plain('${by.calcDisplayname()} invited you');
  }
  final event = room.lastEvent;
  if (event == null) return plain('No messages yet');
  if (isListsEvent(event)) {
    // Not a message, but the SDK can land on one after a gap in the sync.
    ReactionPreviews.of(room.client).replaceRemovedReaction(room);
    return plain('Updated a list');
  }
  if (event.type == EventTypes.Encrypted) {
    return plain('Encrypted message');
  }
  if (event.type == EventTypes.Reaction) return reactionPreview(room, event);
  if (event.redacted) return plain('Message deleted');
  if (isPollStart(event)) {
    final text = pollSnippet(event);
    if (event.senderId == room.client.userID) {
      return RoomPreview(sender: 'You', text: text);
    }
    if (room.isDirectChat) return plain(text);
    return RoomPreview(
      sender: event.senderFromMemoryOrFallback.calcDisplayname(),
      text: text,
    );
  }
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
      return plain(oneLine);
    }
    if (event.senderId == room.client.userID) {
      return RoomPreview(sender: 'You', text: oneLine);
    }
    if (room.isDirectChat) return plain(oneLine);
    final sender = event.senderFromMemoryOrFallback.calcDisplayname();
    return RoomPreview(sender: sender, text: oneLine);
  } catch (_) {
    return plain(event.body);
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
