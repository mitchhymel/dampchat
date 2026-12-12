import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:unicode_emojis/unicode_emojis.dart' as ue;

import '../emotes/image_packs.dart';
import '../formatting/formatted_body.dart';
import '../settings/emoji_picker_prefs.dart';
import '../theme/dampchat_theme.dart';
import 'recent_emoji.dart';
import '../widgets/hover_ink.dart';

/// One choice in the picker. Unicode emoji use the emoji itself as [key];
/// custom image emotes (MSC2545 image packs) use their mxc:// URI as the
/// key and set [image] and [shortcode], which is how they're sent as
/// reactions.
class PickerItem {
  final String key;
  final String label;
  final Uri? image;

  /// The emote's shortcode (without colons), for custom emotes.
  final String? shortcode;

  /// What to type in the composer to use it: `:shortcode:`, or
  /// `:pack~shortcode:` when another pack has the same shortcode.
  final String? insert;

  /// Lower-case words the search matches against.
  final String search;

  const PickerItem({
    required this.key,
    required this.label,
    this.image,
    this.shortcode,
    this.insert,
    this.search = '',
  });
}

/// A tab of the picker: a Unicode category, or an image pack (which shows
/// its [image] as the tab icon).
class PickerSection {
  final String title;
  final IconData icon;
  final Uri? image;
  final List<PickerItem> items;

  const PickerSection({
    required this.title,
    required this.icon,
    required this.items,
    this.image,
  });
}

/// Picker tabs for custom emoji [packs], in their priority order.
List<PickerSection> packSections(List<PackRef> packs) {
  final slugs = flatEmotePacks(packs);
  final slugList = slugs.keys.toList();
  final counts = <String, int>{};
  for (final p in packs) {
    for (final code in p.imagesFor(ImagePackUsage.emoticon).keys) {
      counts[code] = (counts[code] ?? 0) + 1;
    }
  }
  return [
    for (final (i, p) in packs.indexed)
      if (p.imagesFor(ImagePackUsage.emoticon) case final images
          when images.isNotEmpty)
        PickerSection(
          title: p.displayName,
          icon: Icons.emoji_emotions_outlined,
          image: p.avatar,
          items: [
            for (final MapEntry(key: code, value: img) in images.entries)
              PickerItem(
                key: img.url.toString(),
                label: ':$code:',
                image: img.url,
                shortcode: code,
                insert: (counts[code] ?? 0) > 1
                    ? ':${slugList[i]}~$code:'
                    : ':$code:',
                search: [
                  code,
                  img.body ?? '',
                  p.displayName,
                ].join(' ').toLowerCase().replaceAll(RegExp(r'[_-]'), ' '),
              ),
          ],
        ),
  ];
}

/// [items] (one pack's custom emoji) in [sort] order. [recent] is the
/// custom emoji keys, most recently used first ([recentEmotes]), and
/// [counts] how often each was used. Used ones come first (by recency, or
/// by count with ties to the more recent), the rest A to Z by shortcode.
List<PickerItem> sortEmotes(
  List<PickerItem> items,
  EmoteSort sort, {
  List<String> recent = const [],
  Map<String, int> counts = const {},
}) {
  String name(PickerItem i) => (i.shortcode ?? i.label).toLowerCase();
  int az(PickerItem a, PickerItem b) {
    final byName = name(a).compareTo(name(b));
    return byName != 0 ? byName : a.key.compareTo(b.key);
  }

  final sorted = [...items];
  switch (sort) {
    case EmoteSort.alphabetical:
      mergeSort(sorted, compare: az);
    case EmoteSort.recent:
      final rank = {for (final (i, k) in recent.indexed) k: i};
      mergeSort(
        sorted,
        compare: (a, b) {
          final ra = rank[a.key];
          final rb = rank[b.key];
          if (ra != null && rb != null) return ra.compareTo(rb);
          if (ra != null) return -1;
          if (rb != null) return 1;
          return az(a, b);
        },
      );
    case EmoteSort.mostUsed:
      final rank = {for (final (i, k) in recent.indexed) k: i};
      mergeSort(
        sorted,
        compare: (a, b) {
          final ca = counts[a.key] ?? 0;
          final cb = counts[b.key] ?? 0;
          if (ca != cb) return cb.compareTo(ca);
          final ra = rank[a.key];
          final rb = rank[b.key];
          if (ra != null && rb != null) return ra.compareTo(rb);
          if (ra != null) return -1;
          if (rb != null) return 1;
          return az(a, b);
        },
      );
  }
  return sorted;
}

/// Opens the emoji picker and returns the choice, or null. A dialog on
/// wide windows, a sheet from the bottom on phones. Custom emoji come from
/// [packs] (see [availablePacks]).
Future<PickerItem?> showEmojiPicker(
  BuildContext context, {
  required Client client,
  List<PackRef> packs = const [],
}) {
  final c = DampColors.of(context);
  final wide = MediaQuery.sizeOf(context).width >= 600;
  final extra = packSections(packs);
  if (wide) {
    return showDialog<PickerItem>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: c.sidebar,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 400,
          height: 460,
          child: EmojiPicker(
            client: client,
            extraSections: extra,
            onPicked: (item) => Navigator.pop(context, item),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<PickerItem>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => Padding(
      // Keep the search field above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: EmojiPicker(
          client: client,
          extraSections: extra,
          onPicked: (item) => Navigator.pop(context, item),
        ),
      ),
    ),
  );
}

class EmojiPicker extends StatefulWidget {
  final Client client;
  final ValueChanged<PickerItem> onPicked;

  /// Custom emoji packs, shown first after "Recently used".
  final List<PickerSection> extraSections;

  const EmojiPicker({
    required this.client,
    required this.onPicked,
    this.extraSections = const [],
    super.key,
  });

  @override
  State<EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends State<EmojiPicker> {
  final _search = TextEditingController();
  late final List<PickerSection> _sections = [
    ?_recentSection(),
    ...widget.extraSections,
    ...unicodeSections(),
  ];
  int _selected = 0;

  PickerSection? _recentSection() {
    final recent = recentEmoji(widget.client);
    if (recent.isEmpty) return null;
    final byKey = {
      for (final s in [...widget.extraSections, ...unicodeSections()])
        for (final i in s.items) i.key: i,
    };
    return PickerSection(
      title: 'Recently used',
      icon: Icons.schedule,
      items: [
        for (final (key, _) in recent.take(40))
          byKey[key] ??
              (key.startsWith('mxc://')
                  // A custom emoji from a pack this room doesn't have.
                  ? PickerItem(
                      key: key,
                      label: 'Custom emoji',
                      image: Uri.parse(key),
                    )
                  : PickerItem(key: key, label: key)),
      ],
    );
  }

  /// Custom emoji keys with use counts, most recently used first, read
  /// once per opening.
  late final List<(String, int)> _emoteUses = recentEmotes(widget.client);
  late final List<String> _recentEmotes = [
    for (final (key, _) in _emoteUses) key,
  ];
  late final Map<String, int> _emoteCounts = {
    for (final (key, count) in _emoteUses) key: count,
  };

  /// The open tab's items, with an image pack in the chosen sort order.
  List<PickerItem> _sectionItems(PickerSection section, EmoteSort sort) =>
      widget.extraSections.contains(section)
      ? sortEmotes(
          section.items,
          sort,
          recent: _recentEmotes,
          counts: _emoteCounts,
        )
      : section.items;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<PickerItem> _results(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final seen = <String>{};
    final results = [
      for (final s in _sections.skip(
        _sections.first.title == 'Recently used' ? 1 : 0,
      ))
        for (final i in s.items)
          if (words.every(i.search.contains) && seen.add(i.key)) i,
    ];
    // ":fire:" before "heart on fire".
    final q = words.join('_');
    int rank(PickerItem i) => i.label == ':$q:'
        ? 0
        : i.label.startsWith(':$q')
        ? 1
        : 2;
    mergeSort(results, compare: (a, b) => rank(a) - rank(b));
    return results;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<EmoteSort>(
    valueListenable: EmojiPickerPrefs.customSort,
    builder: (context, sort, _) => _build(context, sort),
  );

  Widget _build(BuildContext context, EmoteSort sort) {
    final c = DampColors.of(context);
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final section = _sections[_selected];
    final isPack = !searching && widget.extraSections.contains(section);
    final items = searching ? _results(query) : _sectionItems(section, sort);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _search,
            autofocus: MediaQuery.sizeOf(context).width >= 600,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              final first = _results(_search.text.trim()).firstOrNull;
              if (first != null) widget.onPicked(first);
            },
            style: TextStyle(color: c.text),
            decoration: InputDecoration(
              hintText: 'Search emoji',
              hintStyle: TextStyle(color: c.muted),
              prefixIcon: Icon(Icons.search, color: c.muted),
              filled: true,
              fillColor: c.input,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (!searching)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (var i = 0; i < _sections.length; i++)
                  if (_sections[i].image case final image?)
                    IconButton(
                      tooltip: _sections[i].title,
                      isSelected: i == _selected,
                      style: i == _selected
                          ? IconButton.styleFrom(backgroundColor: c.selected)
                          : null,
                      icon: InlineMxcImage(
                        client: widget.client,
                        mxc: image,
                        height: 22,
                        alt: '',
                      ),
                      onPressed: () => setState(() => _selected = i),
                    )
                  else
                    IconButton(
                      tooltip: _sections[i].title,
                      isSelected: i == _selected,
                      color: c.muted,
                      selectedIcon: Icon(_sections[i].icon, color: c.accent),
                      icon: Icon(_sections[i].icon),
                      onPressed: () => setState(() => _selected = i),
                    ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, isPack ? 0 : 6, 8, isPack ? 0 : 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  searching
                      ? (items.isEmpty ? 'No emoji found' : 'Results')
                      : section.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isPack) _SortButton(sort: sort),
            ],
          ),
        ),
        Expanded(
          // Settings › Reactions › emoji per row, set separately for custom
          // and system emoji. Cells are square, so fewer per row makes them
          // bigger. A list with both kinds (search results, recently used)
          // shows the custom ones first.
          child: ValueListenableBuilder<int>(
            valueListenable: EmojiPickerPrefs.customColumns,
            builder: (context, customColumns, _) => ValueListenableBuilder<int>(
              valueListenable: EmojiPickerPrefs.systemColumns,
              builder: (context, systemColumns, _) => LayoutBuilder(
                builder: (context, constraints) {
                  final custom = [
                    for (final i in items)
                      if (i.image != null) i,
                  ];
                  final system = [
                    for (final i in items)
                      if (i.image == null) i,
                  ];
                  Widget grid(List<PickerItem> list, int columns, bool last) {
                    final cell = (constraints.maxWidth - 16) / columns;
                    return SliverPadding(
                      padding: EdgeInsets.fromLTRB(8, 0, 8, last ? 8 : 4),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                        ),
                        itemCount: list.length,
                        itemBuilder: (context, i) => _EmojiCell(
                          item: list[i],
                          client: widget.client,
                          size: cell,
                          onTap: () => widget.onPicked(list[i]),
                        ),
                      ),
                    );
                  }

                  return CustomScrollView(
                    // Start at the top when switching tabs.
                    key: ValueKey((searching, _selected)),
                    slivers: [
                      if (custom.isNotEmpty)
                        grid(custom, customColumns, system.isEmpty),
                      if (system.isNotEmpty) grid(system, systemColumns, true),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Sort: Recently used" over a custom emoji pack; opens a menu to switch
/// to Most used or Alphabetical. The choice is remembered on this device.
class _SortButton extends StatelessWidget {
  final EmoteSort sort;

  const _SortButton({required this.sort});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return PopupMenuButton<EmoteSort>(
      tooltip: 'Sort custom emoji',
      initialValue: sort,
      onSelected: EmojiPickerPrefs.setCustomSort,
      itemBuilder: (context) => [
        for (final s in EmoteSort.values)
          CheckedPopupMenuItem(
            value: s,
            checked: s == sort,
            child: Text(s.label),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort, size: 16, color: c.muted),
            const SizedBox(width: 4),
            Text(
              sort.label,
              style: TextStyle(
                color: c.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 18, color: c.muted),
          ],
        ),
      ),
    );
  }
}

class _EmojiCell extends StatelessWidget {
  final PickerItem item;
  final Client client;
  final VoidCallback onTap;

  /// Width (and height) of the cell.
  final double size;

  const _EmojiCell({
    required this.item,
    required this.client,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    return Tooltip(
      message: item.label,
      waitDuration: const Duration(milliseconds: 500),
      child: HoverInk(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: image != null
                ? InlineMxcImage(
                    client: client,
                    mxc: image,
                    height: emoteImageSize(size),
                    alt: item.label,
                  )
                : Text(
                    item.key,
                    style: TextStyle(fontSize: emojiFontSize(size)),
                  ),
          ),
        ),
      ),
    );
  }
}

const _categoryIcons = {
  ue.Category.smileysAndEmotion: Icons.emoji_emotions_outlined,
  ue.Category.peopleAndBody: Icons.emoji_people,
  ue.Category.animalsAndNature: Icons.pets,
  ue.Category.foodAndDrink: Icons.fastfood_outlined,
  ue.Category.travelAndPlaces: Icons.directions_car_outlined,
  ue.Category.activities: Icons.sports_soccer,
  ue.Category.objects: Icons.lightbulb_outline,
  ue.Category.symbols: Icons.emoji_symbols,
  ue.Category.flags: Icons.flag_outlined,
};

List<PickerSection>? _unicodeSections;

/// Unicode emoji by category. Leaves out emoji newer than Emoji 17.0, the
/// newest the bundled Noto Color Emoji (lib/theme/emoji_font.dart) draws.
List<PickerSection> unicodeSections() => _unicodeSections ??= () {
  final byCategory = <ue.Category, List<PickerItem>>{};
  final all = [...ue.UnicodeEmojis.allEmojis]
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  for (final e in all) {
    if ((double.tryParse(e.addedIn) ?? 99) > 17.0) continue;
    if (e.obsoletedBy != null) continue;
    byCategory
        .putIfAbsent(e.category, () => [])
        .add(
          PickerItem(
            key: e.emoji,
            label: ':${e.shortName}:',
            search: [
              e.name,
              ...e.shortNames,
              e.subcategory,
            ].join(' ').toLowerCase().replaceAll('_', ' '),
          ),
        );
  }
  return [
    for (final cat in ue.Category.values)
      if (byCategory[cat] case final items?)
        PickerSection(
          title: cat.description,
          icon: _categoryIcons[cat] ?? Icons.emoji_emotions_outlined,
          items: items,
        ),
  ];
}();
