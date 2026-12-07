import 'package:material_ui/material_ui.dart';

import 'dampchat_theme.dart';

/// A built-in palette offered in Settings › Appearance.
class ThemePreset {
  final String name;
  final Brightness brightness;
  final DampColors colors;

  const ThemePreset(this.name, this.brightness, this.colors);
}

DampColors _dark(
  Color accent,
  Color tint, {
  double saturation = 0.12,
  double contrast = 1,
}) => DampColors.generate(
  brightness: Brightness.dark,
  accent: accent,
  tint: tint,
  saturation: saturation,
  contrast: contrast,
);

DampColors _light(Color accent, Color tint, {double saturation = 0.12}) =>
    DampColors.generate(
      brightness: Brightness.light,
      accent: accent,
      tint: tint,
      saturation: saturation,
    );

/// Midnight: true black panels for OLED screens.
const _midnight = DampColors(
  rail: Color(0xFF000000),
  sidebar: Color(0xFF000000),
  chat: Color(0xFF000000),
  input: Color(0xFF16181A),
  hover: Color(0xFF111315),
  selected: Color(0xFF1C2024),
  divider: Color(0xFF1A1D20),
  text: Color(0xFFE8ECEF),
  muted: Color(0xFF8C979F),
  accent: Color(0xFF2EC4B6),
  onAccent: Color(0xFF00211E),
  danger: Color(0xFFEF5F67),
  card: Color(0xFF15181B),
  link: Color(0xFF4EA8F0),
  success: Color(0xFF3BA55C),
  highlight: Color(0xFFF0B429),
);

/// High contrast dark: pure black and white with a bright accent.
const _contrastDark = DampColors(
  rail: Color(0xFF000000),
  sidebar: Color(0xFF000000),
  chat: Color(0xFF000000),
  input: Color(0xFF1F1F1F),
  hover: Color(0xFF262626),
  selected: Color(0xFF3A3A3A),
  divider: Color(0xFFFFFFFF),
  text: Color(0xFFFFFFFF),
  muted: Color(0xFFD0D0D0),
  accent: Color(0xFFFFE14D),
  onAccent: Color(0xFF000000),
  danger: Color(0xFFFF6B6B),
  card: Color(0xFF1F1F1F),
  link: Color(0xFF7CC4FF),
  success: Color(0xFF5CE08A),
  highlight: Color(0xFFFFB347),
);

/// High contrast light: white and black with a deep accent.
const _contrastLight = DampColors(
  rail: Color(0xFFFFFFFF),
  sidebar: Color(0xFFFFFFFF),
  chat: Color(0xFFFFFFFF),
  input: Color(0xFFEDEDED),
  hover: Color(0xFFE0E0E0),
  selected: Color(0xFFCCCCCC),
  divider: Color(0xFF000000),
  text: Color(0xFF000000),
  muted: Color(0xFF333333),
  accent: Color(0xFF00487A),
  onAccent: Color(0xFFFFFFFF),
  danger: Color(0xFFB00020),
  card: Color(0xFFEDEDED),
  link: Color(0xFF0040A8),
  success: Color(0xFF1B6B33),
  highlight: Color(0xFF8A4B00),
);

/// The built-in themes: dark ones first, then light ones.
final themePresets = <ThemePreset>[
  const ThemePreset('Damp', Brightness.dark, DampColors.dark),
  const ThemePreset('Midnight', Brightness.dark, _midnight),
  ThemePreset(
    'Forest',
    Brightness.dark,
    _dark(const Color(0xFF7BC67E), const Color(0xFF2E5E3A), saturation: 0.16),
  ),
  ThemePreset(
    'Dusk',
    Brightness.dark,
    _dark(const Color(0xFFB59CFF), const Color(0xFF4A3A7A), saturation: 0.18),
  ),
  ThemePreset(
    'Ember',
    Brightness.dark,
    _dark(const Color(0xFFFF9A5A), const Color(0xFF6A3A22), saturation: 0.14),
  ),
  ThemePreset(
    'Ocean',
    Brightness.dark,
    _dark(const Color(0xFF4FB3FF), const Color(0xFF1E3E66), saturation: 0.3),
  ),
  ThemePreset(
    'Graphite',
    Brightness.dark,
    _dark(const Color(0xFFE0E0E0), const Color(0xFF808080), saturation: 0),
  ),
  const ThemePreset('High contrast', Brightness.dark, _contrastDark),
  const ThemePreset('Damp light', Brightness.light, DampColors.light),
  ThemePreset(
    'Paper',
    Brightness.light,
    _light(const Color(0xFFB5562B), const Color(0xFFC9A877), saturation: 0.3),
  ),
  ThemePreset(
    'Sky',
    Brightness.light,
    _light(const Color(0xFF1F6FD1), const Color(0xFF6E9ED6), saturation: 0.35),
  ),
  ThemePreset(
    'Blossom',
    Brightness.light,
    _light(const Color(0xFFC2367A), const Color(0xFFD98AB0), saturation: 0.35),
  ),
  ThemePreset(
    'Mint',
    Brightness.light,
    _light(const Color(0xFF138A5B), const Color(0xFF7CC4A5), saturation: 0.3),
  ),
  const ThemePreset('High contrast light', Brightness.light, _contrastLight),
];
