import 'dart:collection';

import 'package:matrix/matrix.dart';

/// The content of a message being sent, protected from being emptied.
///
/// The SDK hands the very map passed to `Room.sendEvent` to the local echo
/// in the timeline, the room's latest event and (on Windows, Linux,
/// Android and iOS) its database cache, and encrypts and sends that same
/// map once the message's turn comes. Some code path empties it in place
/// while it waits (the SDK's `Event.setRedactionEvent` removes every
/// content key from the map it holds), so the message went out with no
/// content at all and showed as "Empty message" for everyone. Seen in a
/// Windows diagnostics log (2026-12-16): the local echo had no keys while
/// still sending, and the synced event had none either.
///
/// Removing keys is ignored here (and logged with where it came from, for
/// Settings > Diagnostics); adding or changing keys still works, as the SDK
/// adds reply and thread relations to it.
class GuardedContent extends MapView<String, dynamic> {
  GuardedContent(Map<String, dynamic> content)
    : super(Map<String, dynamic>.of(content));

  static bool _logged = false;

  void _blocked(String what) {
    // Once per run is enough to find the caller.
    if (_logged) return;
    _logged = true;
    Logs().w(
      'Blocked $what on a message being sent (keys ${keys.toList()})',
      null,
      StackTrace.current,
    );
  }

  @override
  dynamic remove(Object? key) {
    _blocked('remove($key)');
    return this[key];
  }

  @override
  void removeWhere(bool Function(String key, dynamic value) test) {
    _blocked('removeWhere');
  }

  @override
  void clear() => _blocked('clear');
}

/// Whether [content] of an `m.room.message` has lost what it said, so
/// sending it would post an empty message.
bool isEmptiedMessage(String type, Map<String, Object?> content) =>
    type == EventTypes.Message &&
    !content.containsKey('msgtype') &&
    !content.containsKey('body');
