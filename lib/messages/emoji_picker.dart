import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:unicode_emojis/unicode_emojis.dart' as ue;

import '../formatting/formatted_body.dart';
import '../theme/dampchat_theme.dart';
import 'recent_emoji.dart';

/// One choice in the picker. Unicode emoji use the emoji itself as [key];
/// custom image emotes (MSC2545 image packs) will use their mxc:// URI as
/// the key and set [image], which is how they're sent as reactions.
class PickerItem {
  final String key;
  final String label;
  final Uri? image;

  /// Lower-case words the search matches against.
  final String search;

  const PickerItem({
    required this.key,
    required this.label,
    this.image,
    this.search = '',
  });
}

/// A tab of the picker. Image packs from the room and the user's account
/// will slot in as extra sections.
class PickerSection {
  final String title;
  final IconData icon;
  final List<PickerItem> items;

  const PickerSection({
    required this.title,
    required this.icon,
    required this.items,
  });
}

/// Opens the emoji picker and returns the chosen key, or null. A dialog on
/// wide windows, a sheet from the bottom on phones.
Future<String?> showEmojiPicker(
  BuildContext context, {
  required Client client,
}) {
  final c = DampColors.of(context);
  final wide = MediaQuery.sizeOf(context).width >= 600;
  if (wide) {
    return showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: c.sidebar,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 400,
          height: 460,
          child: EmojiPicker(
            client: client,
            onPicked: (key) => Navigator.pop(context, key),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<String>(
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
          onPicked: (key) => Navigator.pop(context, key),
        ),
      ),
    ),
  );
}

class EmojiPicker extends StatefulWidget {
  final Client client;
  final ValueChanged<String> onPicked;

  /// More tabs after the Unicode categories (custom emote packs, later).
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
    ...unicodeSections(),
    ...widget.extraSections,
  ];
  int _selected = 0;

  PickerSection? _recentSection() {
    final recent = recentEmoji(widget.client);
    if (recent.isEmpty) return null;
    final byKey = {
      for (final s in unicodeSections())
        for (final i in s.items) i.key: i,
    };
    return PickerSection(
      title: 'Recently used',
      icon: Icons.schedule,
      items: [
        for (final (key, _) in recent.take(40))
          byKey[key] ?? PickerItem(key: key, label: key),
      ],
    );
  }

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
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final items = searching ? _results(query) : _sections[_selected].items;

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
              if (first != null) widget.onPicked(first.key);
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
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
          child: Text(
            searching
                ? (items.isEmpty ? 'No emoji found' : 'Results')
                : _sections[_selected].title,
            style: TextStyle(
              color: c.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 46,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) => _EmojiCell(
              item: items[i],
              client: widget.client,
              onTap: () => widget.onPicked(items[i].key),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmojiCell extends StatelessWidget {
  final PickerItem item;
  final Client client;
  final VoidCallback onTap;

  const _EmojiCell({
    required this.item,
    required this.client,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    return Tooltip(
      message: item.label,
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Center(
          child: image != null
              ? InlineMxcImage(
                  client: client,
                  mxc: image,
                  height: 28,
                  alt: item.label,
                )
              : Text(item.key, style: const TextStyle(fontSize: 26)),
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

/// Unicode emoji by category. Leaves out emoji newer than Emoji 15.1, which
/// Windows' emoji font can't draw yet.
List<PickerSection> unicodeSections() => _unicodeSections ??= () {
  final byCategory = <ue.Category, List<PickerItem>>{};
  final all = [...ue.UnicodeEmojis.allEmojis]
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  for (final e in all) {
    if ((double.tryParse(e.addedIn) ?? 99) > 15.1) continue;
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
