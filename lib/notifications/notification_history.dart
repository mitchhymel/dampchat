import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One message shown in a room's notification.
class NotifiedMessage {
  final String eventId;
  final String senderId;
  final String senderName;

  /// Preview text, already shortened by [shortenPreview].
  final String text;
  final DateTime time;

  const NotifiedMessage({
    required this.eventId,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.time,
  });

  Map<String, Object?> toJson() => {
    'e': eventId,
    'u': senderId,
    's': senderName,
    'b': text,
    't': time.millisecondsSinceEpoch,
  };

  static NotifiedMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    final e = json['e'], u = json['u'], s = json['s'], b = json['b'];
    final t = json['t'];
    if (e is! String || s is! String || b is! String || t is! int) return null;
    return NotifiedMessage(
      eventId: e,
      senderId: u is String ? u : s,
      senderName: s,
      text: b,
      time: DateTime.fromMillisecondsSinceEpoch(t),
    );
  }
}

/// What a room's notification currently holds: the most recent messages
/// (at most [NotificationHistory.keep]) and how many have arrived since the
/// room was last read.
class RoomNotificationState {
  final int count;
  final List<NotifiedMessage> messages;

  const RoomNotificationState(this.count, this.messages);

  static const empty = RoomNotificationState(0, []);

  String? get latestEventId => messages.isEmpty ? null : messages.last.eventId;
}

/// Remembers the messages behind each room's notification, so a new message
/// can be added to the room's notification instead of replacing it.
///
/// Kept in shared preferences (not memory) because pushes are handled in a
/// separate isolate on Android, and with no cache, so the app and the push
/// handler always see each other's writes.
class NotificationHistory {
  /// How many recent messages a notification shows. Android's own
  /// MessagingStyle shows about this many before it starts dropping the
  /// oldest, and other messaging apps keep a similar handful.
  static const keep = 6;

  static const _prefix = 'notifications.room.';

  final SharedPreferencesAsync _store = SharedPreferencesAsync();

  Future<RoomNotificationState> get(String roomId) async {
    try {
      final raw = await _store.getString('$_prefix$roomId');
      if (raw == null) return RoomNotificationState.empty;
      final json = jsonDecode(raw);
      if (json is! Map) return RoomNotificationState.empty;
      final messages = [
        for (final m in (json['m'] as List? ?? const []))
          ?NotifiedMessage.fromJson(m),
      ];
      final count = json['n'] is int ? json['n'] as int : messages.length;
      return RoomNotificationState(count, messages);
    } catch (_) {
      return RoomNotificationState.empty;
    }
  }

  /// Adds [message] to [roomId]'s notification. [fresh] starts over, e.g.
  /// because the user swiped the old notification away. A message that is
  /// already there (the same event delivered by both sync and push) is not
  /// counted twice: then this returns null.
  Future<RoomNotificationState?> add(
    String roomId,
    NotifiedMessage message, {
    bool fresh = false,
  }) async {
    final old = fresh ? RoomNotificationState.empty : await get(roomId);
    if (old.messages.any((m) => m.eventId == message.eventId)) return null;
    final messages = [...old.messages, message]
      ..sort((a, b) => a.time.compareTo(b.time));
    final kept = messages.length > keep
        ? messages.sublist(messages.length - keep)
        : messages;
    final state = RoomNotificationState(old.count + 1, kept);
    try {
      await _store.setString(
        '$_prefix$roomId',
        jsonEncode({
          'n': state.count,
          'm': [for (final m in kept) m.toJson()],
        }),
      );
    } catch (_) {}
    return state;
  }

  Future<void> clear(String roomId) async {
    try {
      await _store.remove('$_prefix$roomId');
    } catch (_) {}
  }

  Future<void> clearAll() async {
    try {
      final keys = await _store.getKeys();
      for (final key in keys) {
        if (key.startsWith(_prefix)) await _store.remove(key);
      }
    } catch (_) {}
  }
}

/// Longest preview of one message, in characters. Long enough for a
/// sentence or two, short enough that several messages fit in an expanded
/// notification (similar to what Signal and WhatsApp show).
const maxPreviewLength = 120;

/// Turns a message body into a one-line preview: runs of whitespace and
/// line breaks become single spaces, and anything past [maxLength]
/// characters is cut at a word boundary where possible and ends with "…".
String shortenPreview(String text, {int maxLength = maxPreviewLength}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final chars = flat.characters;
  if (chars.length <= maxLength) return flat;
  var cut = chars.take(maxLength - 1).toString();
  final space = cut.lastIndexOf(' ');
  // Prefer ending at a word, unless that throws away too much.
  if (space > cut.length * 0.7) cut = cut.substring(0, space);
  return '${cut.trimRight()}…';
}
