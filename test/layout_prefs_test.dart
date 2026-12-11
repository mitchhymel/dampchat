// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages

import 'package:dampchat/calls/call_dock.dart';
import 'package:dampchat/home/layout_prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();

  test('half of a 4K screen at 200% gets side panels by default', () {
    expect(LayoutPrefs.panelsMinWidth.value, LayoutPrefs.defaultPanelsWidth);
    expect(LayoutPrefs.panelsBesideChat(960), isTrue);
    expect(LayoutPrefs.panelsBesideChat(800), isFalse);
  });

  test('the width is clamped, saved, and the call dock follows it', () async {
    await LayoutPrefs.setPanelsMinWidth(400);
    expect(LayoutPrefs.panelsMinWidth.value, LayoutPrefs.minPanelsWidth);
    await LayoutPrefs.setPanelsMinWidth(1200);
    expect(LayoutPrefs.panelsBesideChat(960), isFalse);
    expect(CallDock.minWindowWidth, 1200);
    expect(
      await SharedPreferencesAsync().getDouble('layout.panels_min_width'),
      1200,
    );
    await LayoutPrefs.setPanelsMinWidth(1000, save: false);
    expect(
      await SharedPreferencesAsync().getDouble('layout.panels_min_width'),
      1200,
    );
  });
}
