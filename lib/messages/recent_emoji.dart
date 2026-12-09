import 'package:matrix/matrix.dart';

/// Account data where Element (and now dampchat) keeps the emoji a user
/// reacts with, so "frequently used" follows them across devices and apps.
/// Content: `{"recent_emoji": [["👍", 12], ["🎉", 3], ...]}`, most recently
/// used first.
const recentEmojiType = 'io.element.recent_emoji';

/// Shown in the quick-react row until the user has history of their own.
const defaultQuickEmoji = ['👍', '❤️', '😂', '😮', '😢', '🎉'];

/// Account data where dampchat keeps the custom emoji (image pack emotes)
/// a user picks, kept apart from [recentEmojiType] because other apps would
/// show the mxc:// keys as raw URLs. Content:
/// `{"recent_emotes": [["mxc://…", 4], ...]}`, most recently used first.
/// Orders the picker's custom emoji when sorted by "Recently used".
const recentEmotesType = 'com.dampchat.recent_emotes';

/// How many entries the account data keeps.
const _maxRecent = 100;

/// How many custom emoji the account data keeps.
const _maxRecentEmotes = 200;

/// (emoji, count) pairs, most recently used first.
List<(String, int)> recentEmoji(Client client) =>
    _readRecent(client, recentEmojiType, 'recent_emoji');

/// Custom emoji (mxc:// URIs) with use counts, most recently used first.
List<(String, int)> recentEmotes(Client client) =>
    _readRecent(client, recentEmotesType, 'recent_emotes');

List<(String, int)> _readRecent(Client client, String type, String field) {
  final list = client.accountData[type]?.content.tryGetList<Object?>(field);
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

/// Counts one use of [key] and moves it to the front. Custom emoji
/// (mxc:// keys) go in [recentEmotesType], Unicode emoji in
/// [recentEmojiType].
Future<void> recordEmojiUse(Client client, String key) async {
  final userId = client.userID;
  if (userId == null || key.isEmpty) return;
  final custom = key.startsWith('mxc://');
  final recent = custom ? recentEmotes(client) : recentEmoji(client);
  final i = recent.indexWhere((e) => e.$1 == key);
  final count = i == -1 ? 1 : recent[i].$2 + 1;
  if (i != -1) recent.removeAt(i);
  recent.insert(0, (key, count));
  try {
    await client.setAccountData(
      userId,
      custom ? recentEmotesType : recentEmojiType,
      {
        custom ? 'recent_emotes' : 'recent_emoji': [
          for (final e in recent.take(custom ? _maxRecentEmotes : _maxRecent))
            [e.$1, e.$2],
        ],
      },
    );
  } catch (e, s) {
    Logs().w('Could not save recent emoji', e, s);
  }
}
