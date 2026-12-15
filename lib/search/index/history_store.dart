import 'dart:convert';

import 'package:matrix/matrix.dart';
import 'package:sqflite/sqflite.dart';

/// The on-device copy of message history that search reads from.
///
/// One SQLite file, separate from the SDK's own database, so it can be
/// measured and deleted on its own (Settings › Search). Holds:
///
/// * `messages`: every text/media message and sticker of every joined room,
///   decrypted, with a lowercased copy of its text (`body`) to match
///   against. An edited message keeps one row: `body` is the newest text and
///   `edit_json` the newest edit, so results show what the message says now.
///   Messages whose room key this device doesn't have are kept encrypted
///   (`decrypted = 0`, `body` null) and retried when keys arrive.
/// * `pending_edits`: edits seen before the message they change. History is
///   read newest first, so an edit usually turns up before its original.
/// * `rooms`: how far each room has been read (see [RoomProgress]).
/// * `meta`: which account the file belongs to.
class HistoryStore {
  final Database db;

  HistoryStore(this.db);

  static const schemaVersion = 1;

  /// Creates the tables if they're missing. Safe to call on every start.
  static Future<HistoryStore> open(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        event_id TEXT PRIMARY KEY,
        room_id TEXT NOT NULL,
        sender TEXT NOT NULL,
        ts INTEGER NOT NULL,
        body TEXT,
        json TEXT NOT NULL,
        edit_json TEXT,
        edit_ts INTEGER,
        decrypted INTEGER NOT NULL
      )''');
    await db.execute('CREATE INDEX IF NOT EXISTS messages_ts ON messages (ts)');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS messages_room_ts ON messages (room_id, ts)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS messages_undecrypted '
      'ON messages (room_id) WHERE decrypted = 0',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_edits (
        target_id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        body TEXT NOT NULL,
        json TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS rooms (
        room_id TEXT PRIMARY KEY,
        back_token TEXT,
        done INTEGER NOT NULL DEFAULT 0,
        head_ts INTEGER
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT
      )''');
    return HistoryStore(db);
  }

  // ── Account ──

  Future<String?> getMeta(String key) async {
    final rows = await db.query(
      'meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String? value) => db.insert('meta', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Empties every table.
  Future<void> clear() => db.transaction((txn) async {
    for (final t in ['messages', 'pending_edits', 'rooms', 'meta']) {
      await txn.delete(t);
    }
  });

  // ── Writing ──

  /// Saves [events] (as they came from the server, decrypted where
  /// possible). Returns how many were messages worth keeping.
  Future<int> addEvents(Iterable<Event> events) async {
    var kept = 0;
    await db.transaction((txn) async {
      for (final e in events) {
        if (await _addEvent(txn, e)) kept++;
      }
    });
    return kept;
  }

  Future<bool> _addEvent(DatabaseExecutor txn, Event e) async {
    if (e.type == EventTypes.Redaction) {
      final target = e.redacts ?? e.content.tryGet<String>('redacts');
      if (target != null) await _forget(txn, target);
      return false;
    }
    if (e.redacted) {
      await _forget(txn, e.eventId);
      return false;
    }
    if (e.type == EventTypes.Encrypted) {
      // Kept so it can be decrypted later; replaced if it already was.
      await txn.insert('messages', {
        'event_id': e.eventId,
        'room_id': e.roomId ?? e.room.id,
        'sender': e.senderId,
        'ts': e.originServerTs.millisecondsSinceEpoch,
        'body': null,
        'json': jsonEncode(_stored(e)),
        'decrypted': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      return true;
    }
    if (!isIndexable(e)) return false;

    final ts = e.originServerTs.millisecondsSinceEpoch;
    final text = searchableText(e).toLowerCase();
    if (e.relationshipType == RelationshipTypes.edit) {
      final target = e.relationshipEventId;
      if (target == null) return false;
      final json = jsonEncode(_stored(e));
      final rows = await txn.query(
        'messages',
        columns: ['sender', 'edit_ts', 'decrypted'],
        where: 'event_id = ?',
        whereArgs: [target],
      );
      if (rows.isNotEmpty && rows.first['decrypted'] == 1) {
        // Only the original sender's edits count.
        if (rows.first['sender'] != e.senderId) return false;
        final editTs = rows.first['edit_ts'] as int?;
        if (editTs != null && editTs >= ts) return false;
        await txn.update(
          'messages',
          {'body': text, 'edit_json': json, 'edit_ts': ts},
          where: 'event_id = ?',
          whereArgs: [target],
        );
        return true;
      }
      final pending = await txn.query(
        'pending_edits',
        columns: ['ts'],
        where: 'target_id = ?',
        whereArgs: [target],
      );
      if (pending.isNotEmpty && (pending.first['ts'] as int) >= ts) {
        return false;
      }
      await txn.insert('pending_edits', {
        'target_id': target,
        'ts': ts,
        'body': text,
        'json': json,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    }

    // An original message (or a reply, or a thread message).
    String? body = text;
    String? editJson;
    int? editTs;
    final pending = await txn.query(
      'pending_edits',
      where: 'target_id = ?',
      whereArgs: [e.eventId],
    );
    if (pending.isNotEmpty) {
      final p = pending.first;
      final edit = jsonDecode(p['json'] as String) as Map<String, Object?>;
      if (edit['sender'] == e.senderId) {
        body = p['body'] as String;
        editJson = p['json'] as String;
        editTs = p['ts'] as int;
      }
      await txn.delete(
        'pending_edits',
        where: 'target_id = ?',
        whereArgs: [e.eventId],
      );
    }
    // Keep an edit already applied to this row (live, then re-read).
    final existing = await txn.query(
      'messages',
      columns: ['edit_json', 'edit_ts', 'body', 'decrypted'],
      where: 'event_id = ?',
      whereArgs: [e.eventId],
    );
    if (existing.isNotEmpty && existing.first['decrypted'] == 1) {
      final had = existing.first['edit_ts'] as int?;
      if (had != null && (editTs == null || had >= editTs)) {
        body = existing.first['body'] as String?;
        editJson = existing.first['edit_json'] as String?;
        editTs = had;
      }
    }
    await txn.insert('messages', {
      'event_id': e.eventId,
      'room_id': e.roomId ?? e.room.id,
      'sender': e.senderId,
      'ts': ts,
      'body': body,
      'json': jsonEncode(_stored(e)),
      'edit_json': editJson,
      'edit_ts': editTs,
      'decrypted': 1,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  }

  Future<void> _forget(DatabaseExecutor txn, String eventId) async {
    await txn.delete('messages', where: 'event_id = ?', whereArgs: [eventId]);
    await txn.delete(
      'pending_edits',
      where: 'target_id = ?',
      whereArgs: [eventId],
    );
    // A redacted edit: the message goes back to what it said before. The
    // older edits aren't kept, so fall back to the original text.
    final rows = await txn.query(
      'messages',
      columns: ['event_id', 'json'],
      where: "edit_json LIKE ?",
      whereArgs: ['%"event_id":${jsonEncode(eventId)}%'],
    );
    for (final r in rows) {
      final original = jsonDecode(r['json'] as String) as Map<String, Object?>;
      await txn.update(
        'messages',
        {
          'body': _textOfJson(original).toLowerCase(),
          'edit_json': null,
          'edit_ts': null,
        },
        where: 'event_id = ?',
        whereArgs: [r['event_id']],
      );
    }
  }

  /// What's stored of an event: no `original_source` (the encrypted copy,
  /// which would double the size) and no local status.
  static Map<String, Object?> _stored(Event e) => e.toJson()
    ..remove('original_source')
    ..remove('status');

  // ── Room progress ──

  Future<Map<String, RoomProgress>> allProgress() async {
    final rows = await db.query('rooms');
    return {
      for (final r in rows)
        r['room_id'] as String: RoomProgress(
          backToken: r['back_token'] as String?,
          done: r['done'] == 1,
          headTs: r['head_ts'] as int?,
        ),
    };
  }

  Future<void> saveProgress(String roomId, RoomProgress p) =>
      db.insert('rooms', {
        'room_id': roomId,
        'back_token': p.backToken,
        'done': p.done ? 1 : 0,
        'head_ts': p.headTs,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Drops rooms the user is no longer in.
  Future<void> forgetRoomsExcept(Set<String> keep) async {
    final rows = await db.rawQuery(
      'SELECT room_id FROM rooms UNION SELECT DISTINCT room_id FROM messages',
    );
    final gone = rows
        .map((r) => r['room_id'] as String)
        .where((id) => !keep.contains(id))
        .toList();
    if (gone.isEmpty) return;
    await db.transaction((txn) async {
      for (final id in gone) {
        await txn.delete('messages', where: 'room_id = ?', whereArgs: [id]);
        await txn.delete('rooms', where: 'room_id = ?', whereArgs: [id]);
      }
    });
  }

  // ── Undecrypted messages ──

  /// Rooms with messages that couldn't be decrypted yet.
  Future<List<String>> roomsWithUndecrypted() async {
    final rows = await db.rawQuery(
      'SELECT DISTINCT room_id FROM messages WHERE decrypted = 0',
    );
    return [for (final r in rows) r['room_id'] as String];
  }

  /// Raw events of [roomId] still encrypted, oldest first after [afterTs].
  Future<List<Map<String, Object?>>> undecrypted(
    String roomId, {
    int afterTs = -1,
    int limit = 200,
  }) async {
    final rows = await db.query(
      'messages',
      columns: ['json', 'ts'],
      where: 'room_id = ? AND decrypted = 0 AND ts > ?',
      whereArgs: [roomId, afterTs],
      orderBy: 'ts ASC',
      limit: limit,
    );
    return [
      for (final r in rows)
        jsonDecode(r['json'] as String) as Map<String, Object?>,
    ];
  }

  // ── Reading ──

  Future<IndexStats> stats() async {
    final rows = await db.rawQuery('''
      SELECT
        SUM(CASE WHEN decrypted = 1 THEN 1 ELSE 0 END) AS ok,
        SUM(CASE WHEN decrypted = 0 THEN 1 ELSE 0 END) AS locked,
        MIN(CASE WHEN decrypted = 1 THEN ts END) AS oldest
      FROM messages''');
    final r = rows.first;
    final oldest = r['oldest'] as int?;
    return IndexStats(
      messages: (r['ok'] as int?) ?? 0,
      undecrypted: (r['locked'] as int?) ?? 0,
      oldest: oldest == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(oldest),
    );
  }

  /// Messages matching every term, newest first.
  ///
  /// [terms] are lowercased substrings, as the on-device search has always
  /// matched them. [roomIds] / [senders] null means any. [since] is
  /// inclusive, [before] exclusive.
  Future<List<IndexedMessage>> search({
    required List<String> terms,
    Set<String>? roomIds,
    Set<String>? senders,
    DateTime? since,
    DateTime? before,
    int limit = 100,
    int offset = 0,
  }) async {
    final where = <String>['decrypted = 1'];
    final args = <Object?>[];
    for (final t in terms) {
      where.add('instr(body, ?) > 0');
      args.add(t);
    }
    void inList(String column, Set<String>? values) {
      if (values == null) return;
      if (values.isEmpty) {
        where.add('0');
        return;
      }
      where.add('$column IN (${List.filled(values.length, '?').join(',')})');
      args.addAll(values);
    }

    // SQLite caps bound values (999 on old builds); past that, rooms are
    // checked by the caller instead.
    if (roomIds == null || roomIds.length < 900) inList('room_id', roomIds);
    if (senders == null || senders.length < 50) inList('sender', senders);
    if (since != null) {
      where.add('ts >= ?');
      args.add(since.millisecondsSinceEpoch);
    }
    if (before != null) {
      where.add('ts < ?');
      args.add(before.millisecondsSinceEpoch);
    }
    final rows = await db.query(
      'messages',
      columns: ['event_id', 'room_id', 'sender', 'json', 'edit_json'],
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'ts DESC',
      limit: limit,
      offset: offset,
    );
    return [
      for (final r in rows)
        IndexedMessage(
          eventId: r['event_id'] as String,
          roomId: r['room_id'] as String,
          sender: r['sender'] as String,
          json: jsonDecode(r['json'] as String) as Map<String, Object?>,
          editJson: r['edit_json'] == null
              ? null
              : jsonDecode(r['edit_json'] as String) as Map<String, Object?>,
        ),
    ];
  }
}

/// How far one room's history has been read.
class RoomProgress {
  /// Where reading older history continues from, or null before the first
  /// page.
  final String? backToken;

  /// The whole history, back to the room's creation, has been read.
  final bool done;

  /// The newest message time read from the server, in ms. Catching up after
  /// a restart reads back to here.
  final int? headTs;

  const RoomProgress({this.backToken, this.done = false, this.headTs});

  RoomProgress copyWith({String? backToken, bool? done, int? headTs}) =>
      RoomProgress(
        backToken: backToken ?? this.backToken,
        done: done ?? this.done,
        headTs: headTs ?? this.headTs,
      );
}

class IndexStats {
  final int messages;
  final int undecrypted;
  final DateTime? oldest;

  const IndexStats({this.messages = 0, this.undecrypted = 0, this.oldest});
}

/// One search result from the store.
class IndexedMessage {
  final String eventId;
  final String roomId;
  final String sender;
  final Map<String, Object?> json;

  /// The newest edit, shown instead of the original when there is one.
  final Map<String, Object?>? editJson;

  const IndexedMessage({
    required this.eventId,
    required this.roomId,
    required this.sender,
    required this.json,
    this.editJson,
  });
}

/// Messages search keeps: text and media, and stickers.
bool isIndexable(Event e) =>
    (e.type == EventTypes.Message || e.type == EventTypes.Sticker) &&
    !e.redacted;

/// The text search matches for [e]: the new text of an edit, plus a file's
/// name.
String searchableText(Event e) => _textOfJson(e.content, fallback: e.body);

String _textOfJson(Map<String, Object?> json, {String? fallback}) {
  final content = json['content'] is Map
      ? (json['content'] as Map).cast<String, Object?>()
      : json;
  final newContent = content['m.new_content'];
  final body = newContent is Map && newContent['body'] is String
      ? newContent['body'] as String
      : content['body'] is String
      ? content['body'] as String
      : fallback ?? '';
  final fileName = content['filename'];
  return fileName is String && fileName != body ? '$body $fileName' : body;
}
