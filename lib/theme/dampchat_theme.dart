import 'package:material_ui/material_ui.dart';

/// dampchat's palette: cool slate panels with a "damp" teal accent. Panels
/// get darker the further left they sit (rail, then room list, then chat).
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
  );

  static DampColors of(BuildContext context) =>
      Theme.of(context).extension<DampColors>()!;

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

  @override
  DampColors copyWith() => this;

  @override
  DampColors lerp(DampColors? other, double t) => t < 0.5 ? this : other!;
}

ThemeData buildDampTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? DampColors.dark : DampColors.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: c.onAccent,
        surface: c.chat,
        onSurface: c.text,
        onSurfaceVariant: c.muted,
        surfaceContainerHighest: c.input,
        error: c.danger,
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: c.chat,
    canvasColor: c.chat,
    dividerColor: c.divider,
    extensions: [c],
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
    dialogTheme: DialogThemeData(backgroundColor: c.sidebar),
    popupMenuTheme: PopupMenuThemeData(color: c.rail),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.rail,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: TextStyle(color: c.text, fontWeight: FontWeight.w600),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.input,
      contentTextStyle: TextStyle(color: c.text),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
