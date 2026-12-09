import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings > App info > Close to system tray (Windows, off by default).
///
/// When on, the window's close button hides dampchat to an icon in the
/// notification area instead of quitting, so it keeps syncing, notifying
/// and badging. Clicking the icon (or a notification, or launching the app
/// again) shows the window; the icon's menu has Open and Quit. The native
/// side is windows/runner/tray_icon.cpp and FlutterWindow's WM_CLOSE.
/// Updates still quit for real (dampchat/app closeWindow).
abstract final class CloseToTray {
  static const _key = 'desktop.closeToTray';
  static const _channel = MethodChannel('dampchat/app');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// The current setting; false where unsupported.
  static final enabled = ValueNotifier<bool>(false);

  /// Reads the saved setting and tells the window. Called once at startup.
  static Future<void> load() async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_key) ?? false;
    } catch (e, s) {
      Logs().w('Could not read the close to tray setting', e, s);
    }
    await _apply();
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
    await _apply();
  }

  static Future<void> _apply() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setCloseToTray', {
        'enabled': enabled.value,
      });
    } catch (e, s) {
      Logs().w('Could not set close to tray', e, s);
    }
  }
}
