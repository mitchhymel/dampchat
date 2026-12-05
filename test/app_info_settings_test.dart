import 'package:dampchat/settings/app_info_settings.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('shows version and build number', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'dampchat',
      packageName: 'com.dampchat.dampchat',
      version: '1.1.0',
      buildNumber: '42',
      buildSignature: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: const AppInfoSettings(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1.1.0 (build 42)'), findsOneWidget);
    expect(find.text('com.dampchat.dampchat'), findsOneWidget);
  });
}
