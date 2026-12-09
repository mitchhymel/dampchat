import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/attachment_sender.dart';

/// An unsent message left in a room's (or thread's) composer.
class Draft {
  /// The Markdown text as typed.
  final String text;

  /// The message being replied to, if any.
  final String? replyToId;

  /// Files attached to the draft. Kept in memory only: they survive
  /// switching rooms but not restarting the app.
  final List<AttachmentSource> files;

  final DateTime time;

  const Draft({
    required this.text,
    this.replyToId,
    this.files = const [],
    required this.time,
  });

  bool get isEmpty => text.trim().isEmpty && files.isEmpty;

  /// One line for the room list, e.g. "see you at 6" or "2 files".
  String get preview {
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.isNotEmpty) return line;
    return files.length == 1 ? files.first.name : '${files.length} files';
  }

  Map<String, Object?> toJson() => {
    'b': text,
    if (replyToId != null) 'r': replyToId,
    't': time.millisecondsSinceEpoch,
  };

  static Draft? fromJson(Object? json) {
    if (json is! Map) return null;
    final b = json['b'], r = json['r'], t = json['t'];
    if (b is! String || b.trim().isEmpty) return null;
    return Draft(
      text: b,
      replyToId: r is String ? r : null,
      time: DateTime.fromMillisecondsSinceEpoch(t is int ? t : 0),
    );
  }
}

/// Unsent messages per room and per thread, so leaving a room keeps what
/// was being written. Text and reply survive restarts (saved on this device
/// only, in shared preferences); attached files are kept until the app
/// closes. One store per signed-in account.
class DraftStore extends ChangeNotifier {
  static final _stores = <String, DraftStore>{};

  static DraftStore of(Client client) => forUser(client.userID ?? '');

  static DraftStore forUser(String userId) =>
      _stores.putIfAbsent(userId, () => DraftStore._(userId));

  /// Forgets the loaded stores, as if the app restarted.
  @visibleForTesting
  static void resetForTest() => _stores.clear();

  /// The key of a room's own composer, or of a thread's in it.
  static String key(String roomId, [String? threadRootId]) =>
      threadRootId == null ? roomId : '$roomId|$threadRootId';

  DraftStore._(this._userId) {
    ready = _load();
  }

  final String _userId;
  final _store = SharedPreferencesAsync();
  final _drafts = <String, Draft>{};

  /// Reply events as they were when saved, so switching back shows the
  /// reply bar at once instead of fetching the event.
  final _replyEvents = <String, Event>{};

  Timer? _saveTimer;

  /// Completes once drafts saved by an earlier run are loaded.
  late final Future<void> ready;

  String get _prefsKey => 'drafts.$_userId';

  Future<void> _load() async {
    try {
      final raw = await _store.getString(_prefsKey);
      if (raw == null) return;
      final json = jsonDecode(raw);
      if (json is! Map) return;
      for (final MapEntry(:key, :value) in json.entries) {
        if (key is! String || _drafts.containsKey(key)) continue;
        final draft = Draft.fromJson(value);
        if (draft != null) _drafts[key] = draft;
      }
      notifyListeners();
    } catch (e) {
      Logs().w('Could not load drafts', e);
    }
  }

  Draft? operator [](String key) => _drafts[key];

  /// The draft in a room's own composer (not its threads').
  Draft? forRoom(String roomId) => _drafts[roomId];

  Event? replyEvent(String key) => _replyEvents[key];

  /// Remembers what's in a composer. Empty text with no files removes the
  /// draft.
  void save(
    String key, {
    required String text,
    Event? replyTo,
    List<AttachmentSource> files = const [],
  }) {
    final old = _drafts[key];
    final draft = Draft(
      text: text,
      replyToId: replyTo?.eventId,
      files: files,
      time: DateTime.now(),
    );
    if (draft.isEmpty) {
      if (old == null) return;
      _drafts.remove(key);
      _replyEvents.remove(key);
    } else {
      if (old != null &&
          old.text == draft.text &&
          old.replyToId == draft.replyToId &&
          listEquals(old.files, draft.files)) {
        return;
      }
      _drafts[key] = draft;
      if (replyTo != null) {
        _replyEvents[key] = replyTo;
      } else {
        _replyEvents.remove(key);
      }
    }
    _scheduleSave();
  }

  void clear(String key) {
    if (_drafts.remove(key) == null) return;
    _replyEvents.remove(key);
    _scheduleSave();
  }

  /// Saves (and updates the room list) shortly after the last change, so
  /// typing doesn't write on every key.
  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), flush);
  }

  /// Writes the drafts now, e.g. when the app goes to the background.
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    notifyListeners();
    await ready;
    try {
      final saved = {
        for (final MapEntry(:key, :value) in _drafts.entries)
          if (value.text.trim().isNotEmpty) key: value.toJson(),
      };
      if (saved.isEmpty) {
        await _store.remove(_prefsKey);
      } else {
        await _store.setString(_prefsKey, jsonEncode(saved));
      }
    } catch (e) {
      Logs().w('Could not save drafts', e);
    }
  }

  /// Forgets every draft of [client]'s account, e.g. on sign out.
  static Future<void> forget(Client client) async {
    final userId = client.userID ?? '';
    final store = _stores.remove(userId);
    store?._saveTimer?.cancel();
    try {
      await SharedPreferencesAsync().remove('drafts.$userId');
    } catch (_) {}
  }
}

/// Saves and restores one composer's draft: its text, reply and files.
/// The page owns the controller and state; this wires them to the store.
class ComposerDraft {
  final Room room;
  final String key;
  final DraftStore store;

  ComposerDraft(this.room, {String? threadRootId})
    : key = DraftStore.key(room.id, threadRootId),
      store = DraftStore.of(room.client);

  /// Calls [apply] with the saved draft, once loaded, then [onReply] with
  /// the message it replies to (fetched if needed; not called if gone).
  Future<void> restore(
    void Function(Draft draft) apply, {
    required void Function(Event reply) onReply,
  }) async {
    await store.ready;
    final draft = store[key];
    if (draft == null) return;
    apply(draft);
    final replyId = draft.replyToId;
    if (replyId == null) return;
    final known = store.replyEvent(key);
    if (known != null) return onReply(known);
    unawaited(
      room
          .getEventById(replyId)
          .then((event) {
            if (event != null) onReply(event);
          })
          .catchError((Object e) => Logs().v('Draft reply not found', e)),
    );
  }

  /// Saves what's in the composer now.
  void save({
    required String text,
    Event? replyTo,
    List<AttachmentSource> files = const [],
  }) => store.save(key, text: text, replyTo: replyTo, files: files);
}
