import 'package:dampchat/media/block_motion.dart';
import 'package:dampchat/media/platform/block_motion_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

void main() {
  test('Windows turns down sensors and leaves other requests alone', () {
    for (final kind in WebviewPermissionKind.values) {
      expect(
        denySensors('https://example.com', kind, false),
        kind == WebviewPermissionKind.otherSensors
            ? WebviewPermissionDecision.deny
            : WebviewPermissionDecision.none,
      );
    }
  });

  test('the script covers events, permission requests and sensor classes', () {
    expect(blockMotionScript, contains("'devicemotion'"));
    expect(blockMotionScript, contains("'deviceorientationabsolute'"));
    expect(blockMotionScript, contains('requestPermission'));
    expect(blockMotionScript, contains("'Accelerometer'"));
    expect(blockMotionScript, isNot(contains('orientationchange')));
  });
}
