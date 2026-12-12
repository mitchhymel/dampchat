import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Rooms things were shared to from other apps, so the "Share to" picker
/// can list them first. Kept on this device only, per account.
class ShareHistory {
  ShareHistory._();

  static const _max = 30;
  static final _store = SharedPreferencesAsync();

  static String _key(String userId) => 'share.history.$userId';

  /// Room ID → (times shared to, last time), most recent first.
  static Future<Map<String, ({int count, DateTime last})>> load(
    String userId,
  ) async {
    try {
      final raw = await _store.getString(_key(userId));
      if (raw == null) return {};
      final json = jsonDecode(raw);
      if (json is! Map) return {};
      final out = <String, ({int count, DateTime last})>{};
      for (final MapEntry(:key, :value) in json.entries) {
        if (key is! String || value is! List || value.length != 2) continue;
        final [c, t] = value;
        if (c is! int || t is! int) continue;
        out[key] = (count: c, last: DateTime.fromMillisecondsSinceEpoch(t));
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  /// Remembers a share to [roomId].
  static Future<void> record(String userId, String roomId) async {
    final history = await load(userId);
    final old = history.remove(roomId);
    final entries = [
      MapEntry(roomId, (count: (old?.count ?? 0) + 1, last: DateTime.now())),
      ...history.entries,
    ]..sort((a, b) => b.value.last.compareTo(a.value.last));
    try {
      await _store.setString(
        _key(userId),
        jsonEncode({
          for (final e in entries.take(_max))
            e.key: [e.value.count, e.value.last.millisecondsSinceEpoch],
        }),
      );
    } catch (_) {
      // Just not remembered.
    }
  }

  /// Ranks rooms in the history: shared to often and lately first. A share
  /// counts half as much for each week since.
  static double score(({int count, DateTime last}) entry, DateTime now) {
    final weeks = now.difference(entry.last).inHours / (24 * 7);
    return entry.count / (1 << weeks.clamp(0, 30).floor());
  }
}
