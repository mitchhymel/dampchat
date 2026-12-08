import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../settings/appearance_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import '../widgets/hover_ink.dart';

/// Space state event (state key "") holding the colors that the space's
/// admins gave its members: `{"users": {"@alice:example.org": "#E0607E"}}`.
/// Every member of the space sees the same colors, in the space and in
/// every room inside it. Changing it needs the power level for this event
/// type (the space's `state_default`, usually moderators, unless set).
const memberColorsType = 'com.dampchat.member_colors';

/// Member colors of spaces, looked up per room and kept up to date.
class MemberColors {
  MemberColors._(this.client) {
    _sub = client.onRoomState.stream.listen((u) {
      final type = u.state.type;
      if (type == memberColorsType ||
          type == EventTypes.SpaceChild ||
          type == EventTypes.SpaceParent) {
        _byRoom.clear();
        revision.value++;
      }
    });
  }

  final Client client;
  // ignore: unused_field
  late final StreamSubscription _sub;

  /// Bumped whenever a space's colors (or which rooms are in which space)
  /// change, so anything showing names can rebuild.
  final revision = ValueNotifier(0);

  /// Merged colors per room id: the closest space wins for each member.
  final _byRoom = <String, Map<String, Color>>{};

  static final _instances = Expando<MemberColors>();

  static MemberColors of(Client client) =>
      _instances[client] ??= MemberColors._(client);

  /// Rebuilds when any member color might have changed.
  static ValueListenable<int> listenable(Client client) => of(client).revision;

  /// The colors stored in [space] itself, by user id.
  static Map<String, Color> inSpace(Room space) {
    final users = space
        .getState(memberColorsType)
        ?.content
        .tryGetMap<String, Object?>('users');
    if (users == null) return const {};
    return {
      for (final MapEntry(:key, :value) in users.entries)
        if (value is String) key: ?parseHexColor(value),
    };
  }

  /// The color [userId] has in [room] (a space, or a room in one), from
  /// the nearest space that gives them one.
  static Color? colorFor(Room room, String userId) =>
      of(room.client)._colorsFor(room)[userId];

  Map<String, Color> _colorsFor(Room room) => _byRoom[room.id] ??= () {
    final out = <String, Color>{};
    for (final space in [if (room.isSpace) room, ...spacesOf(room)]) {
      for (final e in inSpace(space).entries) {
        out.putIfAbsent(e.key, () => e.value);
      }
    }
    return out;
  }();

  /// Gives [userId] [color] in [space], or takes their color away when
  /// [color] is null.
  static Future<void> set(Room space, String userId, Color? color) async {
    final content = Map<String, Object?>.from(
      space.getState(memberColorsType)?.content ?? const {},
    );
    final users = Map<String, Object?>.from(
      content.tryGetMap<String, Object?>('users') ?? const {},
    );
    if (color == null) {
      users.remove(userId);
    } else {
      users[userId] = hexColor(color);
    }
    content['users'] = users;
    await space.client.setRoomStateWithKey(
      space.id,
      memberColorsType,
      '',
      content,
    );
  }
}

/// "#RRGGBB" for [color].
String hexColor(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Reads "#RRGGBB" or "RRGGBB". Null if it isn't one.
Color? parseHexColor(String text) {
  final hex = text.trim().replaceFirst('#', '');
  if (hex.length != 6) return null;
  final v = int.tryParse(hex, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// [color], lightened on dark backgrounds or darkened on light ones until a
/// name in it is easy to read on [background].
Color readableOn(Color color, Color background) {
  if (_contrast(color, background) >= 4) return color;
  final darkBg = background.computeLuminance() < 0.4;
  var hsl = HSLColor.fromColor(color);
  for (var i = 0; i < 20 && _contrast(hsl.toColor(), background) < 4; i++) {
    hsl = hsl.withLightness(
      (hsl.lightness + (darkBg ? 0.04 : -0.04)).clamp(0.0, 1.0),
    );
  }
  return hsl.toColor();
}

/// The color to show [name] (of [userId]) in inside [room]: the color a
/// space gave them, made readable on the chat background, or else their
/// usual color.
Color nameColor(BuildContext context, Room room, String userId, String name) {
  final assigned = MemberColors.colorFor(room, userId);
  if (assigned == null) return DampColors.avatarColor(name);
  return readableOn(assigned, DampColors.of(context).chat);
}

/// A card fill of [base] tinted with [tint], as strongly as keeps [text]
/// and [muted] text on it readable.
Color tintedCardFill(Color base, Color tint, Color text, Color muted) {
  final dark = base.computeLuminance() < 0.4;
  var alpha = dark ? 0.42 : 0.34;
  Color fill() => Color.alphaBlend(tint.withValues(alpha: alpha), base);
  while (alpha > 0.08 &&
      (_contrast(text, fill()) < 7 || _contrast(muted, fill()) < 3)) {
    alpha -= 0.03;
  }
  return fill();
}

/// Colors offered when giving someone a color.
const memberColorPalette = [
  Color(0xFFE53935),
  Color(0xFFE0607E),
  Color(0xFFD81B60),
  Color(0xFFC77DBA),
  Color(0xFF8E6CEF),
  Color(0xFF5E35B1),
  Color(0xFF3A86FF),
  Color(0xFF1E88E5),
  Color(0xFF5BA4C9),
  Color(0xFF00ACC1),
  Color(0xFF2EC4B6),
  Color(0xFF00897B),
  Color(0xFF4CAF7A),
  Color(0xFF7CB342),
  Color(0xFFC0CA33),
  Color(0xFFFDD835),
  Color(0xFFFFB300),
  Color(0xFFF29E4C),
  Color(0xFFF4511E),
  Color(0xFF8D6E63),
  Color(0xFF78909C),
];

/// Space settings › Member colors: who has a color, and (with the
/// permission) giving, changing and removing them.
class MemberColorsSection extends StatelessWidget {
  final Room space;

  /// Wraps the children in the settings page's own section card.
  final Widget Function(List<Widget> children) section;
  final Widget Function(String text) hint;
  final ValueChanged<String> onMessage;

  const MemberColorsSection({
    required this.space,
    required this.section,
    required this.hint,
    required this.onMessage,
    super.key,
  });

  bool get _can => space.canSendEvent(memberColorsType);

  Future<void> _set(BuildContext context, String userId, Color? color) async {
    try {
      await MemberColors.set(space, userId, color);
    } catch (e) {
      onMessage('Could not change the color: $e');
    }
  }

  Future<void> _edit(BuildContext context, User user, Color? current) async {
    final picked = await showModalBottomSheet<_ColorChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _ColorSheet(name: user.calcDisplayname(), current: current),
    );
    if (picked == null || !context.mounted) return;
    await _set(context, user.id, picked.color);
  }

  Future<void> _add(BuildContext context) async {
    final user = await Navigator.of(context).push<User>(
      MaterialPageRoute(builder: (_) => _PickMemberPage(space: space)),
    );
    if (user == null || !context.mounted) return;
    await _edit(context, user, MemberColors.inSpace(space)[user.id]);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: MemberColors.listenable(space.client),
      builder: (context, _, _) {
        final colors = MemberColors.inSpace(space).entries.toList()
          ..sort(
            (a, b) => space
                .unsafeGetUserFromMemoryOrFallback(a.key)
                .calcDisplayname()
                .toLowerCase()
                .compareTo(
                  space
                      .unsafeGetUserFromMemoryOrFallback(b.key)
                      .calcDisplayname()
                      .toLowerCase(),
                ),
          );
        return section([
          hint(
            'Names show in these colors for everyone, in this space and '
            'every room in it.',
          ),
          for (final e in colors)
            Builder(
              builder: (context) {
                final user = space.unsafeGetUserFromMemoryOrFallback(e.key);
                final name = user.calcDisplayname();
                return ListTile(
                  leading: MxcAvatar(
                    client: space.client,
                    mxc: user.avatarUrl,
                    name: name,
                    size: 36,
                  ),
                  title: Text(
                    name,
                    style: TextStyle(
                      color: readableOn(e.value, c.sidebar),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(e.key),
                  trailing: _Swatch(color: e.value, size: 22),
                  onTap: _can ? () => _edit(context, user, e.value) : null,
                );
              },
            ),
          if (_can)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.palette_outlined),
                  label: const Text('Give someone a color'),
                  onPressed: () => _add(context),
                ),
              ),
            )
          else
            hint(
              colors.isEmpty
                  ? 'Nobody has a color yet. Only members with permission '
                        'can give colors.'
                  : "You don't have permission to change colors.",
            ),
          ValueListenableBuilder<bool>(
            valueListenable: AppearancePrefs.tintCards,
            builder: (context, tint, _) => SwitchListTile(
              title: const Text('Color their message cards too'),
              subtitle: const Text(
                'When messages use the Cards style, tint the cards of '
                'members with a color. Just on this device.',
              ),
              value: tint,
              onChanged: AppearancePrefs.setTintCards,
            ),
          ),
        ]);
      },
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;
  final double size;
  final bool selected;

  const _Swatch({required this.color, this.size = 36, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? c.text : c.muted.withValues(alpha: 0.4),
          width: selected ? 3 : 1,
        ),
      ),
      child: selected
          ? Icon(
              Icons.check,
              size: size * 0.55,
              color: color.computeLuminance() > 0.5
                  ? Colors.black
                  : Colors.white,
            )
          : null,
    );
  }
}

/// What the color sheet popped with: a color, or null to remove it.
typedef _ColorChoice = ({Color? color});

class _ColorSheet extends StatefulWidget {
  final String name;
  final Color? current;

  const _ColorSheet({required this.name, required this.current});

  @override
  State<_ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<_ColorSheet> {
  late Color? _color = widget.current;
  late final _hex = TextEditingController(
    text: widget.current == null ? '' : hexColor(widget.current!),
  );

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _pick(Color color) => setState(() {
    _color = color;
    _hex.text = hexColor(color);
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final color = _color;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Color for ${widget.name}',
              style: TextStyle(
                color: c.text,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.name,
              style: TextStyle(
                color: color == null
                    ? c.muted
                    : readableOn(color, Theme.of(context).canvasColor),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final p in memberColorPalette)
                  Semantics(
                    button: true,
                    label: hexColor(p),
                    child: InkWell(
                      mouseCursor: clickCursor,
                      customBorder: const CircleBorder(),
                      onTap: () => _pick(p),
                      child: _Swatch(
                        color: p,
                        selected: color?.toARGB32() == p.toARGB32(),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _hex,
              decoration: const InputDecoration(
                labelText: 'Custom color',
                hintText: '#RRGGBB',
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]')),
                LengthLimitingTextInputFormatter(7),
              ],
              onChanged: (v) {
                final parsed = parseHexColor(v);
                if (parsed != null) setState(() => _color = parsed);
              },
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.current != null)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: c.danger),
                    onPressed: () =>
                        Navigator.pop<_ColorChoice>(context, (color: null)),
                    child: const Text('Remove color'),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: color == null
                      ? null
                      : () => Navigator.pop<_ColorChoice>(context, (
                          color: color,
                        )),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Finds a member of [space] by name. Pops with the user.
class _PickMemberPage extends StatefulWidget {
  final Room space;

  const _PickMemberPage({required this.space});

  @override
  State<_PickMemberPage> createState() => _PickMemberPageState();
}

class _PickMemberPageState extends State<_PickMemberPage> {
  final _search = TextEditingController();
  late final Future<List<User>> _members = widget.space.requestParticipants(
    const [Membership.join, Membership.invite],
  );

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final colors = MemberColors.inSpace(widget.space);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.chat,
        title: const Text('Give someone a color'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Search members by name',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: c.input,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<User>>(
                  future: _members,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(
                        child: Text(
                          "Couldn't load members: ${snap.error}",
                          style: TextStyle(color: c.danger),
                        ),
                      );
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final q = _search.text.trim().toLowerCase();
                    final members =
                        [
                          for (final m in snap.data!)
                            if (q.isEmpty ||
                                m.calcDisplayname().toLowerCase().contains(q) ||
                                m.id.toLowerCase().contains(q))
                              m,
                        ]..sort(
                          (a, b) => a.calcDisplayname().toLowerCase().compareTo(
                            b.calcDisplayname().toLowerCase(),
                          ),
                        );
                    if (members.isEmpty) {
                      return Center(
                        child: Text(
                          q.isEmpty ? 'No members yet.' : 'Nobody matches.',
                          style: TextStyle(color: c.muted),
                        ),
                      );
                    }
                    return ListView.builder(
                      itemCount: members.length,
                      itemBuilder: (context, i) {
                        final m = members[i];
                        final name = m.calcDisplayname();
                        final color = colors[m.id];
                        return ListTile(
                          leading: MxcAvatar(
                            client: widget.space.client,
                            mxc: m.avatarUrl,
                            name: name,
                            size: 40,
                          ),
                          title: Text(name, overflow: TextOverflow.ellipsis),
                          subtitle: Text(m.id, overflow: TextOverflow.ellipsis),
                          trailing: color == null
                              ? null
                              : _Swatch(color: color, size: 22),
                          onTap: () => Navigator.pop(context, m),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
