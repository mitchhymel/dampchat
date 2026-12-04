import 'package:matrix/matrix.dart';

/// Account data where Element (and now dampchat) keeps the emoji a user
/// reacts with, so "frequently used" follows them across devices and apps.
/// Content: `{"recent_emoji": [["👍", 12], ["🎉", 3], ...]}`, most recently
/// used first.
const recentEmojiType = 'io.element.recent_emoji';

/// Shown in the quick-react row until the user has history of their own.
const defaultQuickEmoji = ['👍', '❤️', '😂', '😮', '😢', '🎉'];

/// How many entries the account data keeps.
const _maxRecent = 100;

/// (emoji, count) pairs, most recently used first.
List<(String, int)> recentEmoji(Client client) {
  final list = client.accountData[recentEmojiType]?.content.tryGetList<Object?>(
    'recent_emoji',
  );
  if (list == null) return [];
  final out = <(String, int)>[];
  for (final entry in list) {
    if (entry is! List || entry.length < 2) continue;
    final key = entry[0];
    final count = entry[1];
    if (key is String && key.isNotEmpty && count is num) {
      out.add((key, count.toInt()));
    }
  }
  return out;
}

/// The user's [n] most used emoji (ties go to the more recent), padded with
/// [defaultQuickEmoji].
List<String> frequentEmoji(Client client, {int n = 6}) {
  final recent = recentEmoji(client);
  final order = {for (var i = 0; i < recent.length; i++) recent[i].$1: i};
  final sorted = [...recent]
    ..sort((a, b) {
      final byCount = b.$2.compareTo(a.$2);
      return byCount != 0 ? byCount : order[a.$1]!.compareTo(order[b.$1]!);
    });
  final out = <String>[for (final e in sorted.take(n)) e.$1];
  for (final d in defaultQuickEmoji) {
    if (out.length >= n) break;
    if (!out.contains(d)) out.add(d);
  }
  return out;
}

/// Counts one use of [key] and moves it to the front.
Future<void> recordEmojiUse(Client client, String key) async {
  final userId = client.userID;
  // Custom emotes (mxc:// keys) would show as raw URLs in other apps that
  // read this list, so only Unicode emoji go in it.
  if (userId == null || key.startsWith('mxc://')) return;
  final recent = recentEmoji(client);
  final i = recent.indexWhere((e) => e.$1 == key);
  final count = i == -1 ? 1 : recent[i].$2 + 1;
  if (i != -1) recent.removeAt(i);
  recent.insert(0, (key, count));
  try {
    await client.setAccountData(userId, recentEmojiType, {
      'recent_emoji': [
        for (final e in recent.take(_maxRecent)) [e.$1, e.$2],
      ],
    });
  } catch (e, s) {
    Logs().w('Could not save recent emoji', e, s);
  }
}
