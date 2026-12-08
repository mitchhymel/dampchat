import 'package:material_ui/material_ui.dart';

import '../widgets/fold.dart';
import '../widgets/hover_ink.dart';
import 'emoji_font.dart';

/// dampchat's palette: cool slate panels with a "damp" teal accent. Panels
/// get darker the further left they sit (rail, then room list, then chat).
///
/// Every colour can be changed in Settings › Appearance › Theme colors;
/// [dark] and [light] are the built-in defaults.
class DampColors extends ThemeExtension<DampColors> {
  final Color rail;
  final Color sidebar;
  final Color chat;
  final Color input;
  final Color hover;
  final Color selected;
  final Color divider;
  final Color text;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color danger;

  /// Fill of a message card (Settings › Appearance › Messages › Cards).
  final Color card;

  /// Links in messages and the composer.
  final Color link;

  /// Online dots, verified badges, active calls.
  final Color success;

  /// `:shortcode:`s in the composer that will become an emoji.
  final Color highlight;

  const DampColors({
    required this.rail,
    required this.sidebar,
    required this.chat,
    required this.input,
    required this.hover,
    required this.selected,
    required this.divider,
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.danger,
    required this.card,
    required this.link,
    required this.success,
    required this.highlight,
  });

  static const dark = DampColors(
    rail: Color(0xFF101316),
    sidebar: Color(0xFF171B1F),
    chat: Color(0xFF1E2327),
    input: Color(0xFF2A3036),
    hover: Color(0xFF262C31),
    selected: Color(0xFF323A41),
    divider: Color(0xFF0B0D0F),
    text: Color(0xFFE4E8EB),
    muted: Color(0xFF94A0AA),
    accent: Color(0xFF2EC4B6),
    onAccent: Color(0xFF00211E),
    danger: Color(0xFFEF5F67),
    card: Color(0xFF323A41),
    link: Color(0xFF4EA8F0),
    success: Color(0xFF3BA55C),
    highlight: Color(0xFFF0B429),
  );

  static const light = DampColors(
    rail: Color(0xFFDDE3E7),
    sidebar: Color(0xFFEDF1F3),
    chat: Color(0xFFFFFFFF),
    input: Color(0xFFE6EBEE),
    hover: Color(0xFFE3E9EC),
    selected: Color(0xFFD4DDE2),
    divider: Color(0xFFD0D8DD),
    text: Color(0xFF1A2026),
    muted: Color(0xFF5C6871),
    accent: Color(0xFF0E9C8F),
    onAccent: Color(0xFFFFFFFF),
    danger: Color(0xFFD8343E),
    card: Color(0xFFE6EBEE),
    link: Color(0xFF1A6FC2),
    success: Color(0xFF2E8B4A),
    highlight: Color(0xFFB26A00),
  );

  static DampColors of(BuildContext context) =>
      Theme.of(context).extension<DampColors>()!;

  /// Whether the panels are dark (text is light on them).
  bool get isDark => chat.computeLuminance() < 0.25;

  /// Hidden spoiler block: much darker than the chat background and card
  /// tints, so it stands out in both Flat and Cards styles.
  Color get spoiler => isDark
      ? Color.lerp(rail, const Color(0xFF000000), 0.6)!
      : Color.lerp(text, chat, 0.12)!;

  /// Stable colour for a user or room without an avatar.
  static Color avatarColor(String seed) {
    const palette = [
      Color(0xFF2EC4B6),
      Color(0xFF3A86FF),
      Color(0xFF8E6CEF),
      Color(0xFFE0607E),
      Color(0xFFF29E4C),
      Color(0xFF4CAF7A),
      Color(0xFF5BA4C9),
      Color(0xFFC77DBA),
    ];
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }

  /// The colour slots, in the order Settings shows them.
  static const slots = <ColorSlot>[
    ColorSlot(
      'accent',
      'Accent',
      'Buttons, switches, headings, unread '
          'badges and the selected room',
    ),
    ColorSlot('onAccent', 'Text on accent', 'Labels drawn on the accent'),
    ColorSlot('chat', 'Chat background', 'Behind messages and most pages'),
    ColorSlot('sidebar', 'Room list background', 'The room list and dialogs'),
    ColorSlot(
      'rail',
      'Menus and darkest panel',
      'Menus, tooltips and the '
          'collapsed sidebar',
    ),
    ColorSlot('input', 'Composer and fields', 'Where you type'),
    ColorSlot('card', 'Message cards', 'Cards in the Cards message style'),
    ColorSlot('hover', 'Hover', 'Rows under the mouse'),
    ColorSlot('selected', 'Selected', 'The open room and pressed rows'),
    ColorSlot('divider', 'Dividers', 'Lines between panels'),
    ColorSlot('text', 'Text', 'Messages, names and titles'),
    ColorSlot('muted', 'Secondary text', 'Times, previews and hints'),
    ColorSlot('link', 'Links', 'Links in messages'),
    ColorSlot(
      'highlight',
      'Emoji shortcodes',
      ':shortcodes: in the '
          'composer that will become emoji',
    ),
    ColorSlot('success', 'Success', 'Online dots, verified badges, calls'),
    ColorSlot('danger', 'Danger', 'Errors and destructive actions'),
  ];

  Map<String, Color> toMap() => {
    'accent': accent,
    'onAccent': onAccent,
    'chat': chat,
    'sidebar': sidebar,
    'rail': rail,
    'input': input,
    'card': card,
    'hover': hover,
    'selected': selected,
    'divider': divider,
    'text': text,
    'muted': muted,
    'link': link,
    'highlight': highlight,
    'success': success,
    'danger': danger,
  };

  /// Builds a palette from [map], taking missing slots from [fallback].
  static DampColors fromMap(Map<String, Color> map, DampColors fallback) {
    final f = fallback.toMap();
    Color pick(String k) => map[k] ?? f[k]!;
    return DampColors(
      rail: pick('rail'),
      sidebar: pick('sidebar'),
      chat: pick('chat'),
      input: pick('input'),
      hover: pick('hover'),
      selected: pick('selected'),
      divider: pick('divider'),
      text: pick('text'),
      muted: pick('muted'),
      accent: pick('accent'),
      onAccent: pick('onAccent'),
      danger: pick('danger'),
      card: pick('card'),
      link: pick('link'),
      success: pick('success'),
      highlight: pick('highlight'),
    );
  }

  /// `{"accent": "#2EC4B6", ...}`, for saving and sharing.
  Map<String, String> toJson() =>
      toMap().map((k, v) => MapEntry(k, colorToHex(v)));

  static DampColors fromJson(Object? json, DampColors fallback) {
    if (json is! Map) return fallback;
    final map = <String, Color>{};
    for (final e in json.entries) {
      final c = e.value is String ? parseHexColor(e.value as String) : null;
      if (e.key is String && c != null) map[e.key as String] = c;
    }
    return fromMap(map, fallback);
  }

  DampColors withSlot(String slot, Color color) =>
      fromMap({...toMap(), slot: color}, this);

  /// A whole palette from a background tint and an accent: panels step in
  /// lightness from the darkest (rail) to the chat background, as the
  /// built-in themes do. [tint] sets the hue of the panels and
  /// [saturation] how coloured they are.
  static DampColors generate({
    required Brightness brightness,
    required Color accent,
    required Color tint,
    double saturation = 0.12,
    double contrast = 1,
  }) {
    final h = HSLColor.fromColor(tint).hue;
    Color l(double light, [double? s]) => HSLColor.fromAHSL(
      1,
      h,
      (s ?? saturation).clamp(0.0, 1.0),
      light.clamp(0.0, 1.0),
    ).toColor();
    final dark = brightness == Brightness.dark;
    final on = bestOn(accent);
    if (dark) {
      // contrast < 1 lifts the panels (softer), > 1 pushes them to black.
      double d(double v) => v / contrast;
      return DampColors(
        rail: l(d(0.07)),
        sidebar: l(d(0.10)),
        chat: l(d(0.135)),
        input: l(d(0.19)),
        hover: l(d(0.17)),
        selected: l(d(0.225)),
        divider: l(d(0.04)),
        text: l(0.91, saturation * 0.6),
        muted: l(0.63, saturation * 0.8),
        accent: accent,
        onAccent: on,
        danger: const Color(0xFFEF5F67),
        card: l(d(0.225)),
        link: const Color(0xFF4EA8F0),
        success: const Color(0xFF3BA55C),
        highlight: const Color(0xFFF0B429),
      );
    }
    double b(double v) => 1 - (1 - v) * contrast;
    return DampColors(
      rail: l(b(0.885)),
      sidebar: l(b(0.94)),
      chat: l(b(0.995), saturation * 0.5),
      input: l(b(0.915)),
      hover: l(b(0.905)),
      selected: l(b(0.855)),
      divider: l(b(0.84)),
      text: l(0.12, saturation * 1.2),
      muted: l(0.40, saturation * 1.2),
      accent: accent,
      onAccent: on,
      danger: const Color(0xFFD8343E),
      card: l(b(0.915)),
      link: const Color(0xFF1A6FC2),
      success: const Color(0xFF2E8B4A),
      highlight: const Color(0xFFB26A00),
    );
  }

  @override
  DampColors copyWith() => this;

  @override
  DampColors lerp(DampColors? other, double t) {
    if (other == null) return this;
    final a = toMap(), b = other.toMap();
    return fromMap({
      for (final k in a.keys) k: Color.lerp(a[k], b[k], t)!,
    }, this);
  }
}

/// One colour of a [DampColors] palette, as shown in Settings.
class ColorSlot {
  final String key;
  final String label;
  final String description;

  const ColorSlot(this.key, this.label, this.description);
}

/// `#RRGGBB` (or `#AARRGGBB` when not opaque).
String colorToHex(Color c) {
  final argb = c.toARGB32();
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  final a = argb >>> 24;
  return a == 0xFF
      ? '#${rgb.toUpperCase()}'
      : '#${a.toRadixString(16).padLeft(2, '0')}$rgb'.toUpperCase();
}

/// Parses `#RGB`, `#RRGGBB` or `#AARRGGBB` (the `#` is optional).
Color? parseHexColor(String s) {
  var h = s.trim();
  if (h.startsWith('#')) h = h.substring(1);
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(h)) return null;
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length == 6) h = 'FF$h';
  if (h.length != 8) return null;
  return Color(int.parse(h, radix: 16));
}

/// Near-black or white, whichever reads better on [background].
Color bestOn(Color background) {
  const light = Color(0xFFFFFFFF);
  const dark = Color(0xFF0B1214);
  return contrastRatio(light, background) >= contrastRatio(dark, background)
      ? light
      : dark;
}

/// WCAG contrast ratio of two opaque colours, 1 to 21.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// How avatars are clipped where no corner radius is asked for.
enum AvatarShape {
  circle,
  rounded,
  square;

  static AvatarShape parse(Object? name) => AvatarShape.values.firstWhere(
    (s) => s.name == name,
    orElse: () => circle,
  );
}

/// The non-colour parts of a theme: corner roundness, avatar shape and
/// font. Read with [DampStyle.of].
class DampStyle extends ThemeExtension<DampStyle> {
  /// Corner radius of message cards, the composer, dialogs and buttons.
  final double radius;
  final AvatarShape avatarShape;

  const DampStyle({this.radius = 10, this.avatarShape = AvatarShape.circle});

  static const fallback = DampStyle();

  static DampStyle of(BuildContext context) =>
      Theme.of(context).extension<DampStyle>() ?? fallback;

  /// [radius] scaled for something whose default corner is [base] (the
  /// default [radius] being 10).
  double scaled(double base) => base * radius / 10;

  @override
  DampStyle copyWith({double? radius, AvatarShape? avatarShape}) => DampStyle(
    radius: radius ?? this.radius,
    avatarShape: avatarShape ?? this.avatarShape,
  );

  @override
  DampStyle lerp(DampStyle? other, double t) => t < 0.5 ? this : other!;
}

ThemeData buildDampTheme(
  Brightness brightness, {
  DampColors? colors,
  DampStyle style = DampStyle.fallback,
  String? fontFamily,
}) {
  final c =
      colors ??
      (brightness == Brightness.dark ? DampColors.dark : DampColors.light);
  final r = style.radius;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: c.onAccent,
        secondary: c.accent,
        onSecondary: c.onAccent,
        surface: c.chat,
        onSurface: c.text,
        onSurfaceVariant: c.muted,
        surfaceContainerHighest: c.input,
        surfaceContainerHigh: c.sidebar,
        surfaceContainer: c.sidebar,
        surfaceContainerLow: c.sidebar,
        outline: c.muted,
        outlineVariant: c.divider,
        error: c.danger,
      );
  RoundedRectangleBorder rounded(double base) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(style.scaled(base)),
  );
  final buttonShape = WidgetStatePropertyAll<OutlinedBorder>(rounded(20));
  // Hand cursor on every clickable control, desktop included (Material's
  // default shows it only on the web).
  const cursor = clickCursor;
  const buttonCursor = WidgetStatePropertyAll<MouseCursor?>(cursor);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: fontFamily,
    // Emoji the main font lacks come from the bundled Noto Color Emoji.
    fontFamilyFallback: EmojiFont.fallback,
    scaffoldBackgroundColor: c.chat,
    pageTransitionsTheme: onePanePageTransitions(),
    canvasColor: c.chat,
    dividerColor: c.divider,
    extensions: [c, style],
    appBarTheme: AppBarTheme(
      backgroundColor: c.chat,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: c.sidebar,
      shape: const RoundedRectangleBorder(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.sidebar,
      shape: rounded(28),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.sidebar,
      modalBackgroundColor: c.sidebar,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(style.scaled(28)),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.rail,
      shape: rounded(4),
      mouseCursor: buttonCursor,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.rail),
        shape: WidgetStatePropertyAll(rounded(4)),
        mouseCursor: buttonCursor,
      ),
    ),
    menuButtonTheme: const MenuButtonThemeData(
      style: ButtonStyle(mouseCursor: buttonCursor),
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(mouseCursor: buttonCursor),
    ),
    segmentedButtonTheme: const SegmentedButtonThemeData(
      style: ButtonStyle(mouseCursor: buttonCursor),
    ),
    listTileTheme: const ListTileThemeData(mouseCursor: cursor),
    checkboxTheme: const CheckboxThemeData(mouseCursor: buttonCursor),
    radioTheme: const RadioThemeData(mouseCursor: buttonCursor),
    switchTheme: const SwitchThemeData(mouseCursor: buttonCursor),
    tabBarTheme: const TabBarThemeData(mouseCursor: buttonCursor),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.rail,
        borderRadius: BorderRadius.circular(r > 0 ? 6 : 0),
      ),
      textStyle: TextStyle(color: c.text, fontWeight: FontWeight.w600),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.input,
      contentTextStyle: TextStyle(color: c.text),
      behavior: SnackBarBehavior.floating,
      shape: rounded(4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(shape: buttonShape, mouseCursor: buttonCursor),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(shape: buttonShape, mouseCursor: buttonCursor),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(shape: buttonShape, mouseCursor: buttonCursor),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(shape: buttonShape, mouseCursor: buttonCursor),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: c.onAccent,
      shape: rounded(16),
      mouseCursor: buttonCursor,
    ),
    cardTheme: CardThemeData(color: c.card, shape: rounded(12)),
  );
}
