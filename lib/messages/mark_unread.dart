import 'package:matrix/matrix.dart';

/// Room account data that says which message a "Mark as unread" on a
/// message started from: `{"event_id": "$abc"}`. It's only honoured while
/// the room is also flagged unread (`m.marked_unread`), so another client
/// that reads the room (and clears the flag) makes it stale.
const unreadFromType = 'com.dampchat.unread_from';

/// Set by [markUnreadFrom] until the server echoes the account data back,
/// so a room opened straight away still finds its "New" line.
final _pending = <String, String>{};

/// The message a "Mark as unread" made the first unread one in [room], or
/// null when the room isn't marked unread from a message.
String? unreadFromEventId(Room room) {
  if (!room.markedUnread) return null;
  final pending = _pending[room.id];
  if (pending != null) return pending;
  final id = room.roomAccountData[unreadFromType]?.content.tryGet<String>(
    'event_id',
  );
  return id == null || id.isEmpty ? null : id;
}

/// The newest event older than [event] in [timeline] that has reached the
/// server: where the read marker goes so [event] is the first unread one.
/// Null when [event] is the oldest one loaded.
String? eventBefore(Timeline timeline, Event event) {
  final events = timeline.events; // Newest first.
  final i = events.indexWhere((e) => e.eventId == event.eventId);
  if (i < 0) return null;
  for (var j = i + 1; j < events.length; j++) {
    if (events[j].status.isSynced) return events[j].eventId;
  }
  return null;
}

/// Makes [event] the first unread message in its room: flags the room
/// unread (`m.marked_unread`, so the room list and other clients show it),
/// remembers [event] so the "New" line goes above it next time the room
/// opens, and moves the read marker and private read receipt back to the
/// message before it.
///
/// Servers usually refuse to move read markers backwards (Synapse ignores
/// it), so the flag and [unreadFromType] are what make it work; the marker
/// move is a best effort for servers that allow it.
Future<void> markUnreadFrom(Room room, Event event, Timeline timeline) async {
  final client = room.client;
  _pending[room.id] = event.eventId;
  await client.setAccountDataPerRoom(client.userID!, room.id, unreadFromType, {
    'event_id': event.eventId,
  });
  await room.markUnread(true);
  final before = eventBefore(timeline, event);
  if (before != null) {
    try {
      // Private only: a public receipt moving back would tell others you
      // hadn't seen messages you had.
      await room.setReadMarker(before, mRead: before, public: false);
    } catch (e) {
      Logs().v('Could not move the read marker back', e);
    }
  }
}

/// Forgets a message-level "Mark as unread" (after the room is read).
Future<void> clearUnreadFrom(Room room) async {
  _pending.remove(room.id);
  final id = room.roomAccountData[unreadFromType]?.content.tryGet<String>(
    'event_id',
  );
  if (id == null || id.isEmpty) return;
  final client = room.client;
  await client.setAccountDataPerRoom(
    client.userID!,
    room.id,
    unreadFromType,
    {},
  );
}
