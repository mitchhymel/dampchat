import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../widgets/timed_snack_bar.dart';

/// Account data that holds the user's saved-for-later messages, so the
/// list follows them to every device. Only room and event ids are stored:
/// never any message text, which stays encrypted in its room.
const savedMessagesType = 'com.dampchat.saved_messages';

/// The most messages kept; saving more drops the oldest saved.
const maxSavedMessages = 500;

/// A message the user saved to come back to later.
@immutable
class SavedMessage {
  final String roomId;
  final String eventId;

  /// The thread it's in, so opening it opens the thread.
  final String? threadRootId;

  final DateTime savedAt;

  const SavedMessage({
    required this.roomId,
    required this.eventId,
    required this.savedAt,
    this.threadRootId,
  });

  factory SavedMessage.of(Event event, DateTime savedAt) => SavedMessage(
    roomId: event.room.id,
    eventId: event.eventId,
    threadRootId: event.relationshipType == RelationshipTypes.thread
        ? event.relationshipEventId
        : null,
    savedAt: savedAt,
  );

  Map<String, Object?> toJson() => {
    'room_id': roomId,
    'event_id': eventId,
    'thread_root_id': ?threadRootId,
    'saved_at': savedAt.millisecondsSinceEpoch,
  };

  static SavedMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    final roomId = json['room_id'];
    final eventId = json['event_id'];
    if (roomId is! String || eventId is! String) return null;
    final root = json['thread_root_id'];
    final at = json['saved_at'];
    return SavedMessage(
      roomId: roomId,
      eventId: eventId,
      threadRootId: root is String ? root : null,
      savedAt: DateTime.fromMillisecondsSinceEpoch(at is int ? at : 0),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SavedMessage &&
      other.roomId == roomId &&
      other.eventId == eventId &&
      other.threadRootId == threadRootId &&
      other.savedAt == savedAt;

  @override
  int get hashCode => Object.hash(roomId, eventId, threadRootId, savedAt);
}

/// Reads the saved list from account data content, newest saved first,
/// without duplicates.
List<SavedMessage> parseSavedMessages(Map<String, Object?>? content) {
  final list = content?['saved'];
  if (list is! List) return [];
  final seen = <String>{};
  final out = [
    for (final j in list)
      if (SavedMessage.fromJson(j) case final m? when seen.add(m.eventId)) m,
  ]..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  return out;
}

Map<String, Object?> savedMessagesContent(List<SavedMessage> items) => {
  'saved': [for (final m in items.take(maxSavedMessages)) m.toJson()],
};

/// The user's "save for later" list: messages they can't get to now but
/// mean to come back to. Not favourites: once dealt with, a message is
/// marked done and leaves the list.
class SavedMessages extends ChangeNotifier {
  static final _byClient = Expando<SavedMessages>();

  /// The list for [client]'s signed-in user.
  static SavedMessages of(Client client) {
    final existing = _byClient[client];
    if (existing != null && existing._userId == client.userID) return existing;
    existing?.dispose();
    return _byClient[client] = SavedMessages._(client);
  }

  final Client client;
  final String? _userId;
  StreamSubscription<SyncUpdate>? _sub;
  List<SavedMessage> _items = [];
  Set<String> _ids = {};

  /// Loaded messages, by event id. A null value: it couldn't be found.
  final _events = <String, Future<Event?>>{};

  SavedMessages._(this.client) : _userId = client.userID {
    _read(client.accountData[savedMessagesType]?.content);
    _sub = client.onSync.stream.listen((sync) {
      final changed =
          sync.accountData?.any((e) => e.type == savedMessagesType) ?? false;
      if (changed) _read(client.accountData[savedMessagesType]?.content);
    });
  }

  void _read(Map<String, Object?>? content) {
    _set(parseSavedMessages(content));
  }

  void _set(List<SavedMessage> items) {
    _items = items;
    _ids = {for (final m in items) m.eventId};
    notifyListeners();
  }

  /// Newest saved first.
  List<SavedMessage> get items => _items;

  int get count => _items.length;

  bool isSaved(String eventId) => _ids.contains(eventId);

  /// Adds [event] to the list.
  Future<void> save(Event event) async {
    if (isSaved(event.eventId)) return;
    await _write([SavedMessage.of(event, DateTime.now()), ..._items]);
  }

  /// Marks a message done: it leaves the list. Returns what was removed,
  /// to put back with [restore].
  Future<SavedMessage?> remove(String eventId) async {
    final i = _items.indexWhere((m) => m.eventId == eventId);
    if (i < 0) return null;
    final removed = _items[i];
    await _write([..._items]..removeAt(i));
    return removed;
  }

  /// Puts back a message removed by mistake ("Undo").
  Future<void> restore(SavedMessage message) async {
    if (isSaved(message.eventId)) return;
    await _write(
      [..._items, message]..sort((a, b) => b.savedAt.compareTo(a.savedAt)),
    );
  }

  /// Shows the change at once and writes it to the server, putting the old
  /// list back if that fails.
  Future<void> _write(List<SavedMessage> next) async {
    final before = _items;
    _set(next.take(maxSavedMessages).toList());
    try {
      await client.setAccountData(
        client.userID!,
        savedMessagesType,
        savedMessagesContent(next),
      );
    } catch (e) {
      _set(before);
      rethrow;
    }
  }

  /// The message itself, decrypted, or null if it's gone or out of reach
  /// (deleted, or a room the user has left).
  Future<Event?> eventFor(SavedMessage m) => _events[m.eventId] ??= () async {
    final room = client.getRoomById(m.roomId);
    if (room == null) return null;
    try {
      return await room.getEventById(m.eventId);
    } catch (e) {
      debugPrint('Could not load saved message ${m.eventId}: $e');
      // Try again next time.
      unawaited(Future(() => _events.remove(m.eventId)));
      return null;
    }
  }();

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Whether [event] can be saved: a message that has reached the server.
bool canSaveForLater(Event event) =>
    event.status.isSent && !event.redacted && !event.type.startsWith('m.call');

/// Saves [event] for later, or takes it off the list if it's already
/// there, and says which in a snackbar with Undo.
Future<void> toggleSavedForLater(BuildContext context, Event event) async {
  final saved = SavedMessages.of(event.room.client);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final wasSaved = saved.isSaved(event.eventId);
  try {
    if (wasSaved) {
      final removed = await saved.remove(event.eventId);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          timedSnackBar(
            content: const Text('Removed from saved'),
            action: removed == null
                ? null
                : SnackBarAction(
                    label: 'Undo',
                    onPressed: () => saved.restore(removed).ignore(),
                  ),
          ),
        );
    } else {
      await saved.save(event);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          timedSnackBar(
            content: const Text(
              'Saved for later. Find it under Saved in your '
              'inbox.',
            ),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => saved.remove(event.eventId).ignore(),
            ),
          ),
        );
    }
  } catch (e) {
    messenger?.showSnackBar(
      timedSnackBar(content: Text("Couldn't update your saved messages: $e")),
    );
  }
}

/// The message the mouse pointer is over, for the "save for later"
/// keyboard shortcut. Null when it's over none.
final hoveredMessage = ValueNotifier<Event?>(null);
