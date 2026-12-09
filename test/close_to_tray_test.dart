import 'package:dampchat/desktop/close_to_tray.dart';
import 'package:dampchat/settings/app_info_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dampchat/app');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    CloseToTray.enabled.value = false;
  });

  test('off by default and tells the window at startup', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await CloseToTray.load();
    expect(CloseToTray.enabled.value, isFalse);
    expect(calls.single.method, 'setCloseToTray');
    expect(calls.single.arguments, {'enabled': false});
  });

  test('remembers the setting', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await CloseToTray.setEnabled(true);
    expect(calls.last.arguments, {'enabled': true});
    CloseToTray.enabled.value = false;
    await CloseToTray.load();
    expect(CloseToTray.enabled.value, isTrue);
  });

  test('does nothing off Windows', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await CloseToTray.load();
    expect(calls, isEmpty);
  });

  testWidgets('switch toggles it on Windows only', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.pumpWidget(
      const MaterialApp(home: Material(child: CloseToTrayTile())),
    );
    expect(find.text('Close to system tray'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(CloseToTray.enabled.value, isTrue);
    expect(calls.last.arguments, {'enabled': true});

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(
      const MaterialApp(home: Material(child: CloseToTrayTile())),
    );
    expect(find.text('Close to system tray'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
