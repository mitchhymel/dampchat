import 'package:material_ui/material_ui.dart';

import 'color_picker.dart';
import 'dampchat_theme.dart';
import 'theme_prefs.dart';
import 'theme_presets.dart';
import '../widgets/hover_ink.dart';

/// Settings › Appearance › Theme colors: pick a built-in theme or change
/// any single colour, for the dark and light themes separately. Changes
/// apply to the app as they're made.
class ThemeColorsPage extends StatefulWidget {
  final Brightness initial;

  const ThemeColorsPage({required this.initial, super.key});

  @override
  State<ThemeColorsPage> createState() => _ThemeColorsPageState();
}

class _ThemeColorsPageState extends State<ThemeColorsPage> {
  late Brightness _editing = widget.initial;

  /// Which slots are read against which background, for the picker's
  /// contrast hint.
  static String? _readOn(String slot) => switch (slot) {
    'text' ||
    'muted' ||
    'link' ||
    'highlight' ||
    'success' ||
    'danger' ||
    'accent' => 'chat',
    'onAccent' => 'accent',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<ThemeConfig>(
      valueListenable: ThemePrefs.config,
      builder: (context, config, _) {
        final colors = config.colorsFor(_editing);
        final preset = config.presetName(_editing);
        final map = colors.toMap();
        return Scaffold(
          backgroundColor: c.chat,
          appBar: AppBar(
            backgroundColor: c.sidebar,
            title: const Text('Theme colors'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedButton<Brightness>(
                      segments: const [
                        ButtonSegment(
                          value: Brightness.dark,
                          label: Text('Dark theme'),
                          icon: Icon(Icons.dark_mode_outlined),
                        ),
                        ButtonSegment(
                          value: Brightness.light,
                          label: Text('Light theme'),
                          icon: Icon(Icons.light_mode_outlined),
                        ),
                      ],
                      selected: {_editing},
                      onSelectionChanged: (s) =>
                          setState(() => _editing = s.first),
                    ),
                  ),
                  if (!_inUse(config))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        'The app is using the '
                        '${_editing == Brightness.dark ? 'light' : 'dark'} '
                        'theme right now (Settings › Appearance › Mode), so '
                        'these changes show in the preview only.',
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: ThemePreview(colors: colors, style: config.style),
                  ),
                  const _Heading('Built-in themes'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in themePresets)
                          if (p.brightness == _editing)
                            _PresetTile(
                              preset: p,
                              selected: p.name == preset,
                              onTap: () => ThemePrefs.update(
                                (t) => t.withColors(_editing, p.colors),
                              ),
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    leading: const Icon(Icons.auto_awesome_outlined),
                    title: const Text('Make a theme from one color'),
                    subtitle: const Text(
                      'Pick an accent; the panels get a matching tint.',
                    ),
                    onTap: () => _generate(context, colors),
                  ),
                  const SizedBox(height: 8),
                  _Heading(
                    preset == null ? 'Colors (custom)' : 'Colors ($preset)',
                  ),
                  for (final slot in DampColors.slots)
                    ListTile(
                      leading: _Swatch(map[slot.key]!),
                      title: Text(slot.label),
                      subtitle: Text(slot.description),
                      trailing: Text(
                        colorToHex(map[slot.key]!),
                        style: TextStyle(
                          color: c.muted,
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                      onTap: () async {
                        final on = _readOn(slot.key);
                        final picked = await pickColor(
                          context,
                          initial: map[slot.key]!,
                          title: slot.label,
                          contrastWith: on == null ? null : map[on],
                          contrastLabel: on == 'accent'
                              ? 'Contrast with accent'
                              : 'Contrast with chat background',
                        );
                        if (picked == null) return;
                        var next = colors.withSlot(slot.key, picked);
                        // Keep labels on the accent readable.
                        if (slot.key == 'accent') {
                          next = next.withSlot('onAccent', bestOn(picked));
                        }
                        await ThemePrefs.update(
                          (t) => t.withColors(_editing, next),
                        );
                      },
                    ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.restart_alt),
                        label: Text(
                          'Reset ${_editing == Brightness.dark ? 'dark' : 'light'} '
                          'colors',
                        ),
                        onPressed: () => ThemePrefs.update(
                          (t) => t.withColors(
                            _editing,
                            _editing == Brightness.dark
                                ? DampColors.dark
                                : DampColors.light,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  bool _inUse(ThemeConfig config) => switch (config.mode) {
    ThemeMode.dark => _editing == Brightness.dark,
    ThemeMode.light => _editing == Brightness.light,
    ThemeMode.system => MediaQuery.platformBrightnessOf(context) == _editing,
  };

  Future<void> _generate(BuildContext context, DampColors colors) async {
    final accent = await pickColor(
      context,
      initial: colors.accent,
      title: 'Theme color',
    );
    if (accent == null) return;
    await ThemePrefs.update(
      (t) => t.withColors(
        _editing,
        DampColors.generate(
          brightness: _editing,
          accent: accent,
          tint: accent,
          saturation: 0.18,
        ),
      ),
    );
  }
}

/// A small mock of the app (rail, room list, chat with a card and the
/// composer) drawn in [colors], so a palette can be judged before it's
/// in use.
class ThemePreview extends StatelessWidget {
  final DampColors colors;
  final DampStyle style;
  final double height;

  const ThemePreview({
    required this.colors,
    this.style = DampStyle.fallback,
    this.height = 180,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final r = style.scaled(10);
    Widget line(double w, Color color, {double h = 8}) => Container(
      width: w,
      height: h,
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(h / 2),
      ),
    );
    Widget avatar(Color color) => Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: color,
        shape: style.avatarShape == AvatarShape.circle
            ? BoxShape.circle
            : BoxShape.rectangle,
        borderRadius: style.avatarShape == AvatarShape.rounded
            ? BorderRadius.circular(6)
            : null,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(style.scaled(12)),
      child: SizedBox(
        height: height,
        child: DefaultTextStyle(
          style: TextStyle(color: c.text, fontSize: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 34,
                color: c.rail,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    avatar(c.accent),
                    const SizedBox(height: 6),
                    avatar(c.selected),
                    const SizedBox(height: 6),
                    avatar(c.selected),
                  ],
                ),
              ),
              Container(width: 1, color: c.divider),
              Container(
                width: 110,
                color: c.sidebar,
                padding: const EdgeInsets.all(6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: c.selected,
                        borderRadius: BorderRadius.circular(style.scaled(6)),
                      ),
                      child: Row(
                        children: [
                          avatar(c.accent),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'general',
                              overflow: TextOverflow.clip,
                              maxLines: 1,
                              style: TextStyle(color: c.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final w in [60.0, 44.0])
                      Padding(
                        padding: const EdgeInsets.all(5),
                        child: Row(
                          children: [
                            avatar(c.hover),
                            const SizedBox(width: 5),
                            line(w, c.muted.withValues(alpha: 0.6)),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: Row(
                        children: [
                          avatar(c.hover),
                          const SizedBox(width: 5),
                          line(36, c.text.withValues(alpha: 0.8)),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '3',
                              style: TextStyle(
                                color: c.onAccent,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, color: c.divider),
              Expanded(
                child: Container(
                  color: c.chat,
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          avatar(DampColors.avatarColor('ana')),
                          const SizedBox(width: 6),
                          Text(
                            'Ana',
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text('9:41', style: TextStyle(color: c.muted)),
                        ],
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: c.card,
                          borderRadius: BorderRadius.circular(r),
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'See '),
                              TextSpan(
                                text: 'this link',
                                style: TextStyle(
                                  color: c.link,
                                  decoration: TextDecoration.underline,
                                  decorationColor: c.link,
                                ),
                              ),
                              const TextSpan(text: ' for the plan'),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: c.input,
                          borderRadius: BorderRadius.circular(r),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: 'Message ',
                                      style: TextStyle(color: c.muted),
                                    ),
                                    TextSpan(
                                      text: ':wave:',
                                      style: TextStyle(color: c.highlight),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                              ),
                            ),
                            Icon(Icons.send, size: 14, color: c.accent),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  final ThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _PresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final p = preset.colors;
    return InkWell(
      mouseCursor: clickCursor,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 112,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? c.accent : c.divider,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 44,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(width: 12, color: p.rail),
                    Container(width: 26, color: p.sidebar),
                    Expanded(
                      child: Container(
                        color: p.chat,
                        padding: const EdgeInsets.all(5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(height: 6, width: 40, color: p.text),
                            const SizedBox(height: 4),
                            Container(height: 6, width: 26, color: p.muted),
                            const Spacer(),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                height: 8,
                                width: 18,
                                decoration: BoxDecoration(
                                  color: p.accent,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              preset.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: selected ? c.accent : c.text,
                fontWeight: selected ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;

  const _Swatch(this.color);

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: DampColors.of(context).muted),
    ),
  );
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
    child: Text(
      text,
      style: TextStyle(
        color: DampColors.of(context).accent,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
