import 'package:matrix/matrix.dart';

import 'recent_emoji.dart';

/// Account data with the emoji the quick reaction bars offer, so the
/// choice follows the user to their other devices.
/// Content: `{"mode": "auto" | "chosen",
///            "emoji": [{"key": "👍" | "mxc://…", "shortcode": "party"}, …]}`.
const reactionBarType = 'com.dampchat.reaction_bar';

/// How many emoji the user picks. The desktop hover bar shows the first
/// [hoverCount], the phone long-press bar all of them.
const reactionBarSize = 6;
const hoverCount = 3;

/// One emoji in the bar: a Unicode emoji or a custom emoji's mxc:// URI.
class ReactionBarEmoji {
  final String key;

  /// The custom emoji's shortcode (without colons), sent with reactions.
  final String? shortcode;

  const ReactionBarEmoji(this.key, {this.shortcode});

  bool get isCustom => key.startsWith('mxc://');

  Map<String, Object?> toJson() => {'key': key, 'shortcode': ?shortcode};

  @override
  bool operator ==(Object other) =>
      other is ReactionBarEmoji && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Which emoji the desktop hover bar and the phone long-press bar show.
class ReactionBar {
  /// False: the hover bar shows the 3 last used emoji and the long-press
  /// bar the 6 most used (with the double tap reaction first), as before.
  /// True: both show [chosen].
  final bool useChosen;

  /// The user's own picks, always [reactionBarSize] long.
  final List<ReactionBarEmoji> chosen;

  const ReactionBar({required this.useChosen, required this.chosen});

  static ReactionBar of(Client client) =>
      fromContent(client.accountData[reactionBarType]?.content, client);

  static ReactionBar fromContent(Map<String, Object?>? content, Client client) {
    final picks = <ReactionBarEmoji>[];
    final list = content?.tryGetList<Object?>('emoji') ?? const <Object?>[];
    for (final e in list) {
      final key = e is Map ? e['key'] : e;
      final shortcode = e is Map ? e['shortcode'] : null;
      if (key is! String || key.isEmpty) continue;
      final item = ReactionBarEmoji(
        key,
        shortcode: shortcode is String ? shortcode : null,
      );
      if (!picks.contains(item)) picks.add(item);
      if (picks.length == reactionBarSize) break;
    }
    // Fill empty slots from what the user uses most, so switching to
    // "choose" starts from today's bar instead of blanks.
    for (final key in frequentEmoji(client, n: reactionBarSize * 2)) {
      if (picks.length >= reactionBarSize) break;
      final item = ReactionBarEmoji(key);
      if (!picks.contains(item)) picks.add(item);
    }
    return ReactionBar(
      useChosen: content?.tryGet<String>('mode') == 'chosen',
      chosen: picks,
    );
  }

  /// The emoji the desktop hover toolbar shows.
  List<ReactionBarEmoji> hover(Client client) => useChosen
      ? chosen.take(hoverCount).toList()
      : [
          for (final k in lastUsedEmoji(client, n: hoverCount))
            ReactionBarEmoji(k),
        ];

  ReactionBar copyWith({bool? useChosen, List<ReactionBarEmoji>? chosen}) =>
      ReactionBar(
        useChosen: useChosen ?? this.useChosen,
        chosen: chosen ?? this.chosen,
      );

  /// [chosen] with slot [i] set to [emoji]. If [emoji] already sits in
  /// another slot, the two swap, so the bar never shows one twice.
  ReactionBar withSlot(int i, ReactionBarEmoji emoji) {
    final next = [...chosen];
    final old = next.indexOf(emoji);
    if (old != -1 && old != i) next[old] = next[i];
    next[i] = emoji;
    return copyWith(chosen: next);
  }

  Map<String, Object?> toJson() => {
    'mode': useChosen ? 'chosen' : 'auto',
    'emoji': [for (final e in chosen) e.toJson()],
  };

  Future<void> save(Client client) =>
      client.setAccountData(client.userID!, reactionBarType, toJson());
}
