import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dampchat_theme.dart';
import 'theme_presets.dart';

/// Everything about how the app is themed on this device: light/dark
/// mode, both palettes, text size, corners, avatar shape and font.
@immutable
class ThemeConfig {
  final ThemeMode mode;
  final DampColors dark;
  final DampColors light;

  /// Base text size in points. Flutter's default body text is 14; every
  /// text in the app scales by `fontSize / 14`.
  final double fontSize;
  final DampStyle style;

  /// A font installed on the device, or null for the platform default.
  final String? fontFamily;

  static const minFontSize = 8.0;
  static const maxFontSize = 32.0;
  static const defaultFontSize = 14.0;
  static const maxRadius = 24.0;

  const ThemeConfig({
    this.mode = ThemeMode.dark,
    this.dark = DampColors.dark,
    this.light = DampColors.light,
    this.fontSize = defaultFontSize,
    this.style = DampStyle.fallback,
    this.fontFamily,
  });

  static const initial = ThemeConfig();

  double get textScale => fontSize / defaultFontSize;

  DampColors colorsFor(Brightness b) => b == Brightness.dark ? dark : light;

  ThemeConfig copyWith({
    ThemeMode? mode,
    DampColors? dark,
    DampColors? light,
    double? fontSize,
    DampStyle? style,
    String? Function()? fontFamily,
  }) => ThemeConfig(
    mode: mode ?? this.mode,
    dark: dark ?? this.dark,
    light: light ?? this.light,
    fontSize: fontSize ?? this.fontSize,
    style: style ?? this.style,
    fontFamily: fontFamily == null ? this.fontFamily : fontFamily(),
  );

  ThemeConfig withColors(Brightness b, DampColors c) =>
      b == Brightness.dark ? copyWith(dark: c) : copyWith(light: c);

  Map<String, Object?> toJson() => {
    'dampchat_theme': 1,
    'mode': mode.name,
    'dark': dark.toJson(),
    'light': light.toJson(),
    'font_size': fontSize,
    'radius': style.radius,
    'avatar_shape': style.avatarShape.name,
    'font_family': ?fontFamily,
  };

  /// Reads [json], keeping defaults for anything missing or malformed.
  static ThemeConfig fromJson(Object? json) {
    if (json is! Map) return initial;
    double number(Object? v, double def, double lo, double hi) =>
        v is num ? v.toDouble().clamp(lo, hi) : def;
    final family = json['font_family'];
    return ThemeConfig(
      mode: ThemeMode.values.firstWhere(
        (m) => m.name == json['mode'],
        orElse: () => ThemeMode.dark,
      ),
      dark: DampColors.fromJson(json['dark'], DampColors.dark),
      light: DampColors.fromJson(json['light'], DampColors.light),
      fontSize: number(
        json['font_size'],
        defaultFontSize,
        minFontSize,
        maxFontSize,
      ),
      style: DampStyle(
        radius: number(json['radius'], 10, 0, maxRadius),
        avatarShape: AvatarShape.parse(json['avatar_shape']),
      ),
      fontFamily: family is String && family.trim().isNotEmpty
          ? family.trim()
          : null,
    );
  }

  /// Name of the built-in theme [b]'s palette matches, or null if the
  /// palette was customised.
  String? presetName(Brightness b) {
    final mine = colorsFor(b).toJson();
    for (final p in themePresets) {
      if (p.brightness == b && mapEquals(p.colors.toJson(), mine)) {
        return p.name;
      }
    }
    return null;
  }
}

/// The saved [ThemeConfig], per device in shared preferences. Phones and
/// desktops often want different text sizes, so it isn't synced; use
/// export and import to copy a theme between devices.
class ThemePrefs {
  ThemePrefs._();

  static const _key = 'appearance.theme';
  static final _store = SharedPreferencesAsync();
  static final _config = ValueNotifier<ThemeConfig>(ThemeConfig.initial);
  static Future<void>? _loading;

  /// The theme in use, updated as Settings changes it.
  static ValueListenable<ThemeConfig> get config {
    _loading ??= _load();
    return _config;
  }

  /// Reads the saved theme. main() awaits this before the first frame so
  /// the app doesn't flash the default theme.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final raw = await _store.getString(_key);
      if (raw != null) _config.value = ThemeConfig.fromJson(jsonDecode(raw));
    } catch (_) {
      // Keep the default.
    }
  }

  static Future<void> set(ThemeConfig value) async {
    _config.value = value;
    await _store.setString(_key, jsonEncode(value.toJson()));
  }

  static Future<void> update(ThemeConfig Function(ThemeConfig) change) =>
      set(change(_config.value));

  static Future<void> reset() => set(ThemeConfig.initial);

  /// The theme as pretty-printed JSON, for sharing.
  static String export() =>
      const JsonEncoder.withIndent('  ').convert(_config.value.toJson());

  /// Applies a theme exported by [export]. Throws [FormatException] if
  /// [text] isn't one.
  static Future<void> import(String text) async {
    final Object? json;
    try {
      json = jsonDecode(text.trim());
    } catch (_) {
      throw const FormatException('That isn’t a dampchat theme.');
    }
    if (json is! Map || json['dampchat_theme'] == null) {
      throw const FormatException('That isn’t a dampchat theme.');
    }
    await set(ThemeConfig.fromJson(json));
  }
}
