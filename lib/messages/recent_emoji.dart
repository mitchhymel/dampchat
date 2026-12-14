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

/// Account data with the last few emoji the user reacted with or picked,
/// Unicode and custom (mxc://) mixed, most recent first, so the message
/// hover toolbar can offer them. The two lists above keep counts but can't
/// tell which of a Unicode and a custom emoji came last.
/// Content: `{"recent": ["👍", "mxc://…", ...]}`.
const recentReactionsType = 'com.dampchat.recent_reactions';

/// How many keys [recentReactionsType] keeps. Enough to order the
/// picker's mixed "Recently used" tab as well as the hover toolbar.
const _maxRecentReactions = 40;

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

/// The [n] emoji the user used last, Unicode and custom together, most
/// recent first. Before [recentReactionsType] has any history it falls back
/// to the Element list, the custom list, then [defaultQuickEmoji].
List<String> lastUsedEmoji(Client client, {int n = 3}) {
  final out = <String>[];
  void add(String key) {
    if (out.length < n && key.isNotEmpty && !out.contains(key)) out.add(key);
  }

  final list = client.accountData[recentReactionsType]?.content
      .tryGetList<Object?>('recent');
  for (final k in list ?? const <Object?>[]) {
    if (k is String) add(k);
  }
  for (final e in recentEmoji(client)) {
    add(e.$1);
  }
  for (final e in recentEmotes(client)) {
    add(e.$1);
  }
  defaultQuickEmoji.forEach(add);
  return out;
}

/// Up to [n] emoji the user used, Unicode and custom (mxc://) together,
/// most recent first, for the picker's "Recently used" tab. The mixed
/// [recentReactionsType] list gives the true order of the latest ones; past
/// it, the Unicode and custom lists (each in its own recency order) are
/// taken in turn, since their relative order isn't known.
List<String> recentlyUsedEmoji(Client client, {int n = 40}) {
  final out = <String>[];
  final seen = <String>{};
  void add(String key) {
    if (out.length < n && key.isNotEmpty && seen.add(key)) out.add(key);
  }

  final mixed = client.accountData[recentReactionsType]?.content
      .tryGetList<Object?>('recent');
  for (final k in mixed ?? const <Object?>[]) {
    if (k is String) add(k);
  }
  final unicode = [for (final e in recentEmoji(client)) e.$1];
  final custom = [for (final e in recentEmotes(client)) e.$1];
  for (var i = 0; i < unicode.length || i < custom.length; i++) {
    if (i < unicode.length) add(unicode[i]);
    if (i < custom.length) add(custom[i]);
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
  await _recordLastUsed(client, userId, key);
}

Future<void> _recordLastUsed(Client client, String userId, String key) async {
  final old = client.accountData[recentReactionsType]?.content
      .tryGetList<Object?>('recent');
  final keys = <String>[
    key,
    for (final k in old ?? const <Object?>[])
      if (k is String && k.isNotEmpty && k != key) k,
  ];
  // Already first: nothing to save.
  if (old != null && old.isNotEmpty && old.first == key) return;
  try {
    await client.setAccountData(userId, recentReactionsType, {
      'recent': keys.take(_maxRecentReactions).toList(),
    });
  } catch (e, s) {
    Logs().w('Could not save last used emoji', e, s);
  }
}
