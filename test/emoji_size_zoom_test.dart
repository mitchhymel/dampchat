// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages

import 'package:dampchat/emotes/big_emoji.dart';
import 'package:dampchat/settings/emote_size_prefs.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/theme/text_zoom.dart';
import 'package:dampchat/theme/theme_prefs.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('splitEmojiRuns', () {
    test('separates emoji from text', () {
      expect(splitEmojiRuns('hi 😀 there 👋🏽!'), [
        ('hi ', false),
        ('😀', true),
        (' there ', false),
        ('👋🏽', true),
        ('!', false),
      ]);
    });

    test('joins neighbouring emoji and keeps ZWJ sequences whole', () {
      expect(splitEmojiRuns('👨‍👩‍👧🇫🇷'), [('👨‍👩‍👧🇫🇷', true)]);
    });

    test('leaves text symbols and plain digits alone', () {
      expect(splitEmojiRuns('© 2026 ™'), [('© 2026 ™', false)]);
      expect(splitEmojiRuns('no emoji'), [('no emoji', false)]);
    });
  });

  test('emoji font size gives the asked height on screen', () {
    final size = EmoteSizePrefs.emojiFontSize(height: 40, textScale: 2);
    // The text scaler multiplies the 2 back in; the glyph is 128/109 em.
    expect(size * 2 * EmoteSizePrefs.emojiGlyphHeight, closeTo(40, 1e-9));
  });

  test('sync makes system emoji follow custom emoji sizes', () async {
    await EmoteSizePrefs.setSystemText(30);
    await EmoteSizePrefs.setSystemReaction(20);
    await EmoteSizePrefs.setTextEmote(64);
    await EmoteSizePrefs.setReaction(40);
    expect(
      EmoteSizePrefs.systemEffective.value,
      const SystemEmojiSize(text: 30, reaction: 20),
    );
    await EmoteSizePrefs.setSyncWithCustom(true);
    expect(
      EmoteSizePrefs.systemEffective.value,
      const SystemEmojiSize(text: 64, reaction: 40),
    );
    await EmoteSizePrefs.setTextEmote(null);
    expect(EmoteSizePrefs.systemEffective.value.text, isNull);
    await EmoteSizePrefs.setSyncWithCustom(false);
    expect(EmoteSizePrefs.systemEffective.value.text, 30);
  });

  test('text size steps stay in range', () {
    expect(TextZoom.stepped(14, 1), 15);
    expect(TextZoom.stepped(32, 3), ThemeConfig.maxFontSize);
    expect(TextZoom.stepped(8, -1), ThemeConfig.minFontSize);
    expect(TextZoom.stepped(14.4, -1), 13);
  });

  group('TextZoom', () {
    late ScrollController scroll;

    Future<void> pump(WidgetTester tester) async {
      await ThemePrefs.set(ThemeConfig.initial);
      scroll = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDampTheme(Brightness.dark),
          home: TextZoom(
            child: ListView(
              controller: scroll,
              children: [
                for (var i = 0; i < 100; i++)
                  SizedBox(height: 50, child: Text('row $i')),
              ],
            ),
          ),
        ),
      );
    }

    Future<void> wheel(WidgetTester tester, double dy) async {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(const Offset(200, 200));
      await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
      await tester.pump();
    }

    testWidgets('Ctrl+wheel changes text size instead of scrolling', (
      tester,
    ) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await wheel(tester, -100);
      expect(ThemePrefs.config.value.fontSize, 15);
      await wheel(tester, 100);
      await wheel(tester, 100);
      expect(ThemePrefs.config.value.fontSize, 13);
      expect(scroll.offset, 0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      // Without Ctrl the wheel scrolls as usual.
      await wheel(tester, 100);
      expect(ThemePrefs.config.value.fontSize, 13);
      expect(scroll.offset, greaterThan(0));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Ctrl+plus, Ctrl+minus and Ctrl+0', (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      expect(ThemePrefs.config.value.fontSize, 16);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      expect(ThemePrefs.config.value.fontSize, 15);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      expect(ThemePrefs.config.value.fontSize, 14);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('two-finger pinch out makes text bigger', (tester) async {
      await pump(tester);
      final a = await tester.startGesture(const Offset(300, 300), pointer: 1);
      final b = await tester.startGesture(const Offset(400, 300), pointer: 2);
      for (var i = 1; i <= 10; i++) {
        await a.moveTo(Offset(300 - i * 5.0, 300));
        await b.moveTo(Offset(400 + i * 5.0, 300));
      }
      await a.up();
      await b.up();
      // 100 px apart -> 200 px apart: a few steps up.
      expect(ThemePrefs.config.value.fontSize, greaterThan(15));
      final before = ThemePrefs.config.value.fontSize;

      final c = await tester.startGesture(const Offset(200, 300), pointer: 3);
      final d = await tester.startGesture(const Offset(500, 300), pointer: 4);
      for (var i = 1; i <= 10; i++) {
        await c.moveTo(Offset(200 + i * 10.0, 300));
        await d.moveTo(Offset(500 - i * 10.0, 300));
      }
      await c.up();
      await d.up();
      expect(ThemePrefs.config.value.fontSize, lessThan(before));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('suppressed while a page zooms itself', (tester) async {
      await pump(tester);
      TextZoom.suppress.value++;
      addTearDown(() => TextZoom.suppress.value--);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await wheel(tester, -100);
      expect(ThemePrefs.config.value.fontSize, 14);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
  });
}
