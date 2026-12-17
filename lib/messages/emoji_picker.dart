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
import '../widgets/resizable_dialog.dart';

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

/// Opens the emoji picker and returns the choice, or null. On wide windows
/// a dialog whose edges and corners can be dragged to resize it (the size
/// is remembered on this device); a sheet from the bottom on phones. Custom
/// emoji come from [packs] (see [availablePacks]).
Future<PickerItem?> showEmojiPicker(
  BuildContext context, {
  required Client client,
  List<PackRef> packs = const [],
}) async {
  final c = DampColors.of(context);
  final wide = MediaQuery.sizeOf(context).width >= 600;
  final extra = packSections(packs);
  if (wide) {
    final size = await EmojiPickerPrefs.dialogSize();
    if (!context.mounted) return null;
    return showDialog<PickerItem>(
      context: context,
      builder: (context) => ResizableDialog(
        initialSize: size,
        defaultSize: EmojiPickerPrefs.defaultDialogSize,
        minSize: EmojiPickerPrefs.minDialogSize,
        onResized: EmojiPickerPrefs.setDialogSize,
        backgroundColor: c.sidebar,
        child: ValueListenableBuilder<bool>(
          valueListenable: EmojiPickerPrefs.resizeGrowsEmoji,
          builder: (context, grow, _) => EmojiPicker(
            client: client,
            extraSections: extra,
            // Settings › Reactions › Resizing the picker.
            baseWidth: grow ? null : EmojiPickerPrefs.defaultDialogSize.width,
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

/// Title of the picker's first tab, the emoji used lately.
const recentSectionTitle = 'Recently used';

class EmojiPicker extends StatefulWidget {
  final Client client;
  final ValueChanged<PickerItem> onPicked;

  /// Custom emoji packs, shown first after "Recently used".
  final List<PickerSection> extraSections;

  /// The width at which the emoji-per-row settings apply exactly. Set for
  /// the resizable dialog: wider (or narrower) than this fits more (or
  /// fewer) per row, so the emoji keep their size and resizing shows more
  /// of them. Null: always the set number per row.
  final double? baseWidth;

  const EmojiPicker({
    required this.client,
    required this.onPicked,
    this.extraSections = const [],
    this.baseWidth,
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

  /// Unicode and custom emoji used lately, mixed, most recent first.
  /// Custom emoji from a pack this room doesn't offer still show (they work
  /// as reactions by their mxc:// URI).
  PickerSection? _recentSection() {
    final recent = recentlyUsedEmoji(widget.client);
    if (recent.isEmpty) return null;
    final byKey = {
      for (final s in [...widget.extraSections, ...unicodeSections()])
        for (final i in s.items) i.key: i,
    };
    return PickerSection(
      title: recentSectionTitle,
      icon: Icons.schedule,
      items: [
        for (final key in recent)
          byKey[key] ??
              (key.startsWith('mxc://')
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
        _sections.first.title == recentSectionTitle ? 1 : 0,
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
    final isRecent = !searching && section.title == recentSectionTitle;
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
          // bigger. Search results show the custom ones first, in their own
          // grid; "Recently used" keeps its order and mixes the two the way
          // Settings › Reactions › "Recently used sizes" says.
          child: ValueListenableBuilder<int>(
            valueListenable: EmojiPickerPrefs.customColumns,
            builder: (context, customPerRow, _) => ValueListenableBuilder<int>(
              valueListenable: EmojiPickerPrefs.systemColumns,
              builder: (context, systemPerRow, _) =>
                  ValueListenableBuilder<RecentEmojiSizing>(
                    valueListenable: EmojiPickerPrefs.recentSizing,
                    builder: (context, sizing, _) => LayoutBuilder(
                      builder: (context, constraints) {
                        final base = widget.baseWidth;
                        int fit(int n) => base == null
                            ? n
                            : (n * (constraints.maxWidth - 16) / (base - 16))
                                  .round()
                                  .clamp(EmojiPickerPrefs.minColumns, 1000);
                        final customColumns = fit(customPerRow);
                        final systemColumns = fit(systemPerRow);
                        if (isRecent) {
                          return SingleChildScrollView(
                            key: ValueKey((searching, _selected)),
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                            child: MixedEmojiWrap(
                              width: constraints.maxWidth - 16,
                              count: items.length,
                              isCustom: (i) => items[i].image != null,
                              customColumns: customColumns,
                              systemColumns: systemColumns,
                              sizing: sizing,
                              cell: (i, size) => _EmojiCell(
                                item: items[i],
                                client: widget.client,
                                size: size,
                                onTap: () => widget.onPicked(items[i]),
                              ),
                            ),
                          );
                        }
                        final custom = [
                          for (final i in items)
                            if (i.image != null) i,
                        ];
                        final system = [
                          for (final i in items)
                            if (i.image == null) i,
                        ];
                        Widget grid(
                          List<PickerItem> list,
                          int columns,
                          bool last,
                        ) {
                          final cell = (constraints.maxWidth - 16) / columns;
                          return SliverPadding(
                            padding: EdgeInsets.fromLTRB(8, 0, 8, last ? 8 : 4),
                            sliver: SliverGrid.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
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
                            if (system.isNotEmpty)
                              grid(system, systemColumns, true),
                          ],
                        );
                      },
                    ),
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

/// Emoji of both kinds in one flow, in order, sized by [sizing]: all at
/// the system size, all at the custom size (both a regular grid), or each
/// at its own size, which makes rows of mixed heights that don't line up
/// in columns. [width] is the space for a row; a kind's cell is
/// width / its per-row count, so a row of one kind fills it exactly.
class MixedEmojiWrap extends StatelessWidget {
  final double width;
  final int count;
  final bool Function(int index) isCustom;
  final int customColumns;
  final int systemColumns;
  final RecentEmojiSizing sizing;
  final Widget Function(int index, double size) cell;

  const MixedEmojiWrap({
    required this.width,
    required this.count,
    required this.isCustom,
    required this.customColumns,
    required this.systemColumns,
    required this.sizing,
    required this.cell,
    super.key,
  });

  /// Cell width (and height) of item [i]. A hair under the exact fraction
  /// so rounding never pushes the last cell of a full row onto the next.
  double sizeOf(int i) {
    final columns = switch (sizing) {
      RecentEmojiSizing.customAsSystem => systemColumns,
      RecentEmojiSizing.systemAsCustom => customColumns,
      RecentEmojiSizing.ownSizes => isCustom(i) ? customColumns : systemColumns,
    };
    return width / columns - 0.01;
  }

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (var i = 0; i < count; i++)
        SizedBox.square(dimension: sizeOf(i), child: cell(i, sizeOf(i))),
    ],
  );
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
