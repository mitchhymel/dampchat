import 'package:dampchat/rooms/room_background.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/theme/theme_prefs.dart';
import 'package:dampchat/theme/theme_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('theme config survives a JSON round trip', () {
    final config = ThemeConfig(
      mode: ThemeMode.system,
      dark: DampColors.dark.withSlot('accent', const Color(0xFFFF0000)),
      fontSize: 20,
      style: const DampStyle(radius: 3, avatarShape: AvatarShape.square),
      fontFamily: 'Georgia',
    );
    final back = ThemeConfig.fromJson(config.toJson());
    expect(back.mode, ThemeMode.system);
    expect(back.dark.accent, const Color(0xFFFF0000));
    expect(back.light.toJson(), DampColors.light.toJson());
    expect(back.fontSize, 20);
    expect(back.style.radius, 3);
    expect(back.style.avatarShape, AvatarShape.square);
    expect(back.fontFamily, 'Georgia');
    expect(back.presetName(Brightness.dark), isNull);
    expect(back.presetName(Brightness.light), 'Damp light');
  });

  test('bad or partial theme JSON falls back to defaults', () {
    final t = ThemeConfig.fromJson({
      'font_size': 99,
      'dark': {'text': 'nope', 'accent': '#00f'},
    });
    expect(t.fontSize, ThemeConfig.maxFontSize);
    expect(t.dark.accent, const Color(0xFF0000FF));
    expect(t.dark.text, DampColors.dark.text);
    expect(ThemeConfig.fromJson('x').mode, ThemeMode.dark);
  });

  test('every preset keeps text and accent labels readable', () {
    for (final p in themePresets) {
      final c = p.colors;
      expect(
        contrastRatio(c.text, c.chat),
        greaterThan(7),
        reason: '${p.name} text',
      );
      expect(
        contrastRatio(c.muted, c.chat),
        greaterThan(3.5),
        reason: '${p.name} muted',
      );
      expect(
        contrastRatio(c.onAccent, c.accent),
        greaterThan(3),
        reason: '${p.name} on accent',
      );
      expect(c.isDark, p.brightness == Brightness.dark, reason: p.name);
    }
  });

  test('hex colours parse and print', () {
    expect(parseHexColor('#2ec4b6'), const Color(0xFF2EC4B6));
    expect(parseHexColor('abc'), const Color(0xFFAABBCC));
    expect(parseHexColor('#12345'), isNull);
    expect(colorToHex(const Color(0xFF2EC4B6)), '#2EC4B6');
  });

  test('chat background content', () {
    expect(ChatBackground.fromJson({}).isNone, isTrue);
    expect(
      ChatBackground.fromJson({'color': '#112233'}).color,
      const Color(0xFF112233),
    );
    final img = ChatBackground.fromJson({
      'image': 'mxc://hs/abc',
      'dim': 5,
      'blur': 4,
    });
    expect(img.image, Uri.parse('mxc://hs/abc'));
    expect(img.dim, 0.9);
    expect(ChatBackground.fromJson(img.toJson()), img);
    expect(ChatBackground.fromJson({'image': 'https://x/y'}).isNone, isTrue);
  });
}
