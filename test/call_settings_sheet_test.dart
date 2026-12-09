import 'package:dampchat/calls/call_prefs.dart';
import 'package:dampchat/settings/call_settings.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('in-call settings show switches without the tests', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (call) async => call.method == 'getSources'
          ? {'sources': <Object>[]}
          : null,
    );
    await tester.binding.setSurfaceSize(const Size(900, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520, maxHeight: 700),
              child: const CallSettings(inCallSheet: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Voice & video'), findsOneWidget);
    expect(find.text('Noise suppression'), findsOneWidget);
    expect(find.text('Echo cancellation'), findsOneWidget);
    expect(find.text('Test camera'), findsNothing);
    expect(find.text('Test microphone'), findsNothing);

    await tester.tap(find.text('Noise suppression'));
    await tester.pumpAndSettle();
    expect(CallPrefs.noiseSuppression.value, isFalse);
  });
}
