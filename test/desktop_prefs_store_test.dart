import 'dart:convert';
import 'dart:io';

import 'package:dampchat/desktop/desktop_prefs_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('prefs');
    path = '${dir.path}/shared_preferences.json';
  });

  tearDown(() => dir.delete(recursive: true));

  /// A fresh app launch over the same file.
  Future<void> launch() async {
    final file = DesktopPrefsFile(Future.value(path));
    SharedPreferencesStorePlatform.instance = DesktopPrefsStore(file);
    SharedPreferencesAsyncPlatform.instance = DesktopPrefsAsyncStore(file);
    SharedPreferences.resetStatic();
  }

  Map<String, dynamic> onDisk() =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  test('saving through one API keeps what the other saved', () async {
    await launch();
    final async = SharedPreferencesAsync();
    await async.setString('drafts.@a:b', '{}');
    final legacy = await SharedPreferences.getInstance();
    await legacy.setBool('desktop.closeToTray', true);
    // Before the fix this write dropped desktop.closeToTray from the file.
    await async.setString('theme', 'dusk');
    await async.setStringList('list', ['x', 'y']);

    await launch();
    final again = await SharedPreferences.getInstance();
    expect(again.getBool('desktop.closeToTray'), isTrue);
    expect(await SharedPreferencesAsync().getString('theme'), 'dusk');
    expect(await SharedPreferencesAsync().getString('drafts.@a:b'), '{}');
    expect(await SharedPreferencesAsync().getStringList('list'), ['x', 'y']);
    expect(onDisk()['flutter.desktop.closeToTray'], isTrue);
  });

  test('reads settings saved by the stock plugin', () async {
    File(path).writeAsStringSync(
      jsonEncode({'flutter.desktop.closeToTray': true, 'sidebar.width': 300.0}),
    );
    await launch();
    expect(
      (await SharedPreferences.getInstance()).getBool('desktop.closeToTray'),
      isTrue,
    );
    expect(await SharedPreferencesAsync().getDouble('sidebar.width'), 300.0);
  });

  test('falls back to the backup when the file is cut short', () async {
    await launch();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('desktop.closeToTray', true);
    await prefs.setInt('other', 1); // the first save is now the backup
    File(path).writeAsStringSync('{"flutter.desktop.clo');

    await launch();
    expect(
      (await SharedPreferences.getInstance()).getBool('desktop.closeToTray'),
      isTrue,
    );
  });

  test('legacy clear only removes flutter. keys', () async {
    await launch();
    await SharedPreferencesAsync().setBool('async.key', true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('a', true);
    await prefs.clear();
    await launch();
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    expect(await SharedPreferencesAsync().getBool('async.key'), isTrue);
  });

  test('many quick saves all land', () async {
    await launch();
    final async = SharedPreferencesAsync();
    await Future.wait([for (var i = 0; i < 50; i++) async.setInt('k$i', i)]);
    await launch();
    expect(await SharedPreferencesAsync().getInt('k49'), 49);
    expect(onDisk().length, 50);
  });
}
