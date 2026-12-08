import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import 'mxc_avatar.dart';
import 'hover_ink.dart';

/// Someone (or everyone) who can be mentioned with `@` in the composer.
class MentionOption {
  /// What goes into the composer: the SDK's mention text for the user
  /// (`@Name`, `@[Display Name]`, `@[Name]#1234` or the full id), which
  /// the sender turns into a pill and `m.mentions` entry, or `@room`.
  final String insert;

  /// Shown in the list: the display name, or "@everyone".
  final String title;

  /// The Matrix id, or what @everyone does.
  final String subtitle;

  final Uri? avatar;

  /// The @everyone entry (an `@room` mention).
  final bool everyone;

  const MentionOption({
    required this.insert,
    required this.title,
    required this.subtitle,
    this.avatar,
    this.everyone = false,
  });
}

/// Room members (and @everyone, when the user may notify the whole room)
/// matching [query], the text typed after `@`. Names starting with the
/// query come first, then names with a word starting with it, then ids
/// starting with it, then ids containing it.
List<MentionOption> matchMentions(Room room, String query, {int limit = 30}) {
  final q = query.toLowerCase();
  final me = room.client.userID;
  final members = room.getParticipants([Membership.join, Membership.invite])
    ..removeWhere((u) => u.id == me);
  members.sort(
    (a, b) => a.calcDisplayname().toLowerCase().compareTo(
      b.calcDisplayname().toLowerCase(),
    ),
  );

  int? rank(User u) {
    if (q.isEmpty) return 0;
    final name = u.calcDisplayname().toLowerCase();
    final id = u.id.toLowerCase();
    if (name.startsWith(q)) return 0;
    if (name.split(RegExp(r'[\s._-]+')).any((w) => w.startsWith(q))) {
      return 1;
    }
    final localpart = id.substring(1).split(':').first;
    if (localpart.startsWith(q) || id.startsWith(q)) return 2;
    if (localpart.contains(q)) return 3;
    return null;
  }

  final ranked = <(int, User)>[
    for (final u in members)
      if (rank(u) case final r?) (r, u),
  ];
  // Stable sort keeps alphabetical order within a rank.
  final byRank = [
    for (var r = 0; r <= 3; r++)
      for (final e in ranked)
        if (e.$1 == r) e.$2,
  ];
  final users = [
    for (final u in byRank.take(limit))
      MentionOption(
        insert: u.mention,
        title: u.calcDisplayname(),
        subtitle: u.id,
        avatar: u.avatarUrl,
      ),
  ];

  final everyoneMatches =
      me != null &&
      room.canSendNotification(me) &&
      (q.isEmpty || 'everyone'.startsWith(q) || 'room'.startsWith(q));
  if (!everyoneMatches) return users;
  const everyone = MentionOption(
    insert: '@room',
    title: '@everyone',
    subtitle: 'Notify everyone in this room',
    everyone: true,
  );
  // Before people once the user is typing it, after them otherwise.
  return q.isEmpty ? [...users, everyone] : [everyone, ...users];
}

/// The list of people shown above the composer while typing `@name`.
/// Tap one, or use Up/Down and Enter/Tab on a keyboard.
class MentionSuggestions extends StatefulWidget {
  final List<MentionOption> items;
  final int selected;
  final Client client;
  final ValueChanged<MentionOption> onPick;

  const MentionSuggestions({
    required this.items,
    required this.selected,
    required this.client,
    required this.onPick,
    super.key,
  });

  static const rowHeight = 48.0;

  @override
  State<MentionSuggestions> createState() => _MentionSuggestionsState();
}

class _MentionSuggestionsState extends State<MentionSuggestions> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(MentionSuggestions old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  /// Scrolls the keyboard-selected row into view.
  void _reveal() {
    if (!_scroll.hasClients) return;
    const h = MentionSuggestions.rowHeight;
    final top = widget.selected * h;
    final pos = _scroll.position;
    if (top < pos.pixels) {
      _scroll.jumpTo(top);
    } else if (top + h > pos.pixels + pos.viewportDimension) {
      _scroll.jumpTo(top + h - pos.viewportDimension);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    const h = MentionSuggestions.rowHeight;
    return Container(
      constraints: const BoxConstraints(maxHeight: h * 5 + 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.selected)),
      ),
      child: ListView.builder(
        controller: _scroll,
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: widget.items.length,
        itemExtent: h,
        itemBuilder: (context, i) {
          final item = widget.items[i];
          final selected = i == widget.selected;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: HoverInk(
              borderRadius: BorderRadius.circular(6),
              onTap: () => widget.onPick(item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: selected ? c.selected : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    if (item.everyone)
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.campaign_outlined,
                          size: 18,
                          color: c.onAccent,
                        ),
                      )
                    else
                      MxcAvatar(
                        client: widget.client,
                        mxc: item.avatar,
                        name: item.title,
                        size: 32,
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
