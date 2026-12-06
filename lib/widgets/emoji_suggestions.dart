import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/formatted_body.dart';
import '../messages/emoji_picker.dart';
import '../theme/dampchat_theme.dart';

/// The shortcode of [item] without colons, lower-case (`+1`, `party_parrot`).
String _name(PickerItem item) => item.label.replaceAll(':', '').toLowerCase();

/// Emoji to suggest for [query], the text typed after `:`.
///
/// With an empty query: the user's [frequent] emoji (most used first), then
/// [custom] emoji (the room's image packs), so the list is never empty.
///
/// Otherwise, in tiers: shortcode equals the query, shortcode starts with
/// it, a word of the shortcode or of the emoji's name starts with it, then
/// shortcode or name contains it. Within a tier, frequently used emoji come
/// first, then custom emoji, then Unicode emoji in their usual order.
List<PickerItem> matchEmoji(
  String query, {
  required List<PickerItem> custom,
  required List<PickerItem> unicode,
  List<String> frequent = const [],
  int limit = 40,
}) {
  final q = query.toLowerCase();
  final byKey = <String, PickerItem>{};
  for (final i in [...custom, ...unicode]) {
    byKey.putIfAbsent(i.key, () => i);
    // Recent emoji saved by other apps may lack (or add) the U+FE0F
    // variation selector, so look them up either way.
    byKey.putIfAbsent(i.key.replaceAll('\u{FE0F}', ''), () => i);
  }
  PickerItem? lookup(String key) =>
      byKey[key] ?? byKey[key.replaceAll('\u{FE0F}', '')];

  final freqRank = <String, int>{};
  for (final (n, key) in frequent.indexed) {
    final item = lookup(key);
    if (item != null) freqRank.putIfAbsent(item.key, () => n);
  }

  if (q.isEmpty) {
    final seen = <String>{};
    return [
      for (final key in frequent)
        if (lookup(key) case final item? when seen.add(item.key)) item,
      for (final item in custom)
        if (seen.add(item.key)) item,
    ].take(limit).toList();
  }

  final words = q.replaceAll(RegExp(r'[_-]'), ' ').trim();
  final splitter = RegExp(r'[\s_-]+');
  int? tier(PickerItem i) {
    final name = _name(i);
    if (name == q) return 0;
    if (name.startsWith(q)) return 1;
    if (words.isNotEmpty &&
        (name.split(splitter).any((w) => w.startsWith(words)) ||
            i.search.split(splitter).any((w) => w.startsWith(words)) ||
            (words.contains(' ') && i.search.contains(words)))) {
      return 2;
    }
    if (name.contains(q) || (words.length >= 2 && i.search.contains(words))) {
      return 3;
    }
    return null;
  }

  final seen = <String>{};
  final hits = <(int, int, int, PickerItem)>[];
  for (final (n, i) in [...custom, ...unicode].indexed) {
    if (!seen.add(i.key)) continue;
    final t = tier(i);
    if (t == null) continue;
    hits.add((t, freqRank[i.key] ?? 1 << 20, n, i));
  }
  hits.sort((a, b) {
    var c = a.$1.compareTo(b.$1);
    if (c != 0) return c;
    c = a.$2.compareTo(b.$2);
    if (c != 0) return c;
    return a.$3.compareTo(b.$3);
  });
  return [for (final h in hits.take(limit)) h.$4];
}

/// The list of emoji shown above the composer while typing `:name`. Tap
/// one, or use Up/Down and Enter/Tab on a keyboard.
class EmojiSuggestions extends StatefulWidget {
  final List<PickerItem> items;
  final int selected;
  final Client? client;
  final ValueChanged<PickerItem> onPick;

  /// "Frequently used", shown above the list while nothing is typed yet.
  final String? title;

  const EmojiSuggestions({
    required this.items,
    required this.selected,
    required this.client,
    required this.onPick,
    this.title,
    super.key,
  });

  static const rowHeight = 40.0;

  @override
  State<EmojiSuggestions> createState() => _EmojiSuggestionsState();
}

class _EmojiSuggestionsState extends State<EmojiSuggestions> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(EmojiSuggestions old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
    if (old.items != widget.items && widget.selected == 0) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  /// Scrolls the keyboard-selected row into view.
  void _reveal() {
    if (!_scroll.hasClients) return;
    const h = EmojiSuggestions.rowHeight;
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
    const h = EmojiSuggestions.rowHeight;
    final client = widget.client;
    final title = widget.title;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.selected)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Text(
                title,
                style: TextStyle(
                  color: c.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: h * 6 + 8),
            child: ListView.builder(
              controller: _scroll,
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: widget.items.length,
              itemExtent: h,
              itemBuilder: (context, i) {
                final item = widget.items[i];
                final image = item.image;
                final selected = i == widget.selected;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: InkWell(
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
                          SizedBox(
                            width: 28,
                            child: Center(
                              child: image != null && client != null
                                  ? InlineMxcImage(
                                      client: client,
                                      mxc: image,
                                      height: 24,
                                      alt: item.label,
                                    )
                                  : Text(
                                      item.key,
                                      style: const TextStyle(fontSize: 20),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              item.insert ?? item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: c.text, fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
