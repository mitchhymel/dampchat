import 'dart:io';
import 'dart:typed_data';

import 'package:dampchat/settings/appearance_preview.dart';
import 'package:dampchat/settings/appearance_settings.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('room list spacing', () {
    test('Compact and Comfortable keep the old row sizes', () {
      final compact = RoomListSpacing(RoomListSpacing.compact);
      expect(compact.avatar, 48);
      expect(
        compact.inner,
        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      );
      expect(
        compact.outer,
        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      );
      expect(compact.nameSize, 15.5);
      expect(compact.threadShowsLatest, isFalse);

      final comfy = RoomListSpacing(RoomListSpacing.comfortable);
      expect(comfy.avatar, 52);
      expect(
        comfy.inner,
        const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      );
      expect(
        comfy.outer,
        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      );
      expect(comfy.lineGap, 6);
      expect(comfy.threadShowsLatest, isTrue);
    });

    test('presets are exact slider stops', () {
      const d = RoomListSpacing.divisions;
      bool isStop(double v) {
        final step = v * d;
        return (step - step.round()).abs() < 1e-9;
      }

      expect(isStop(RoomListSpacing.compact), isTrue);
      expect(isStop(RoomListSpacing.comfortable), isTrue);
    });

    test('rows grow steadily and never go negative', () {
      double last = -1;
      for (var i = 0; i <= RoomListSpacing.divisions; i++) {
        final s = RoomListSpacing(i / RoomListSpacing.divisions);
        final height = s.inner.vertical + s.outer.vertical + s.avatar;
        expect(height, greaterThanOrEqualTo(last));
        expect(s.outer.vertical, greaterThanOrEqualTo(0));
        last = height;
      }
    });

    test('labels name the presets', () {
      expect(RoomListSpacing.label(RoomListSpacing.compact), 'Compact');
      expect(RoomListSpacing.label(RoomListSpacing.comfortable), 'Comfortable');
      expect(RoomListSpacing.label(1), '100%');
    });
  });

  testWidgets('an old Compact choice carries over to the slider', (
    tester,
  ) async {
    final store = InMemorySharedPreferencesAsync.withData({
      'appearance.room_list_density': 'compact',
    });
    SharedPreferencesAsyncPlatform.instance = store;
    final spacing = AppearancePrefs.roomListSpacing;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(spacing.value, RoomListSpacing.compact);
  });

  for (final style in MessageListStyle.values) {
    testWidgets('message preview draws in ${style.name}', (tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      await AppearancePrefs.setMessageListStyle(style);
      await tester.runAsync(_loadFonts);
      tester.view.physicalSize = const Size(900, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDampTheme(Brightness.dark).copyWith(
            textTheme: Typography.whiteMountainView.apply(fontFamily: 'Roboto'),
          ),
          home: const Scaffold(
            body: DefaultTextStyle(
              style: TextStyle(fontFamily: 'Roboto'),
              child: SingleChildScrollView(child: MessageStylePreview()),
            ),
          ),
        ),
      );
      expect(find.text('Are we still on for Saturday?'), findsOneWidget);
      expect(find.text('Yes! See you at 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final out = Platform.environment['PREVIEW_SHOTS'];
      if (out != null) {
        await expectLater(
          find.byType(MessageStylePreview),
          matchesGoldenFile('$out/${style.name}.png'),
        );
      }
    });
  }
}

bool _fontsLoaded = false;

/// Real glyphs instead of test boxes, for the optional screenshots.
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto')
    ..addFont(_bytes('$dir/Roboto-Regular.ttf'))
    ..addFont(_bytes('$dir/Roboto-Medium.ttf'));
  final icons = FontLoader('MaterialIcons')
    ..addFont(_bytes('$dir/MaterialIcons-Regular.otf'));
  await roboto.load();
  await icons.load();
  _fontsLoaded = true;
}

Future<ByteData> _bytes(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());
