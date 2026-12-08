import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Puts the running AppImage in the Linux application menu, the way the
/// Windows installer adds a Start menu shortcut.
///
/// Writes `~/.local/share/applications/com.dampchat.dampchat.desktop` (the
/// app's GTK application id, so docks match the window to it and show the
/// unread badge) pointing at the AppImage file, plus its icon. It's
/// rewritten whenever the AppImage moves. `TryExec` hides the entry if the
/// AppImage is deleted. Only the entry this app wrote is ever replaced or
/// removed: one without the [_marker] line (from `install-desktop-entry.sh`
/// or a tool like AppImageLauncher) is left alone.
class LinuxDesktopEntry {
  LinuxDesktopEntry._();

  static const appId = 'com.dampchat.dampchat';
  static const _enabledKey = 'linux.app_menu_entry';
  static const _marker = 'X-Dampchat-AppImage=true';

  /// The AppImage file this copy runs from, or null when it isn't one.
  /// The AppImage runtime sets `APPIMAGE` to the file's absolute path.
  static String? get appImagePath {
    if (kIsWeb || !Platform.isLinux) return null;
    final path = Platform.environment['APPIMAGE'];
    if (path == null || path.isEmpty || !File(path).existsSync()) return null;
    return path;
  }

  static String get _dataHome {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.isNotEmpty) return xdg;
    return p.join(Platform.environment['HOME'] ?? '', '.local', 'share');
  }

  static File get _desktopFile =>
      File(p.join(_dataHome, 'applications', '$appId.desktop'));

  static File get _iconFile => File(
    p.join(_dataHome, 'icons', 'hicolor', '512x512', 'apps', '$appId.png'),
  );

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? true;
  }

  static Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    await sync();
  }

  /// Adds, updates or removes the entry to match the setting. Never throws.
  static Future<void> sync() async {
    final appImage = appImagePath;
    if (appImage == null) return;
    try {
      final file = _desktopFile;
      final existing = file.existsSync() ? await file.readAsString() : null;
      final ours = existing == null || existing.contains(_marker);
      if (!await isEnabled()) {
        if (existing != null && ours) await file.delete();
        return;
      }
      if (!ours) return;
      final content = desktopEntry(appImage);
      if (existing != content) {
        await file.parent.create(recursive: true);
        await file.writeAsString(content);
      }
      final appDir = Platform.environment['APPDIR'];
      final icon = appDir == null ? null : File(p.join(appDir, '$appId.png'));
      if (icon != null && icon.existsSync() && !_iconFile.existsSync()) {
        await _iconFile.parent.create(recursive: true);
        await icon.copy(_iconFile.path);
      }
      // Some menus only notice new entries after this; it's optional.
      await Process.run('update-desktop-database', [
        file.parent.path,
      ]).catchError((Object _) => ProcessResult(0, 0, '', ''));
    } catch (e) {
      debugPrint('Linux desktop entry: $e');
    }
  }

  /// The .desktop file for an AppImage at [appImage].
  @visibleForTesting
  static String desktopEntry(String appImage) =>
      '''
[Desktop Entry]
Type=Application
Name=dampchat
Comment=Matrix chat
Exec=${_quoteExec(appImage)} %U
TryExec=${_escape(appImage)}
Icon=$appId
Terminal=false
Categories=Network;InstantMessaging;Chat;
StartupWMClass=$appId
$_marker
''';

  /// Escapes a value of type string (backslash, newline, tab).
  static String _escape(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('\n', r'\n').replaceAll('\t', r'\t');

  /// Quotes a path as one Exec argument (Desktop Entry spec: inside double
  /// quotes, `"`, `` ` ``, `$` and `\` get a backslash; `%` doubles), then
  /// escapes the result as a string value.
  static String _quoteExec(String path) {
    final quoted = path
        .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
        .replaceAll('%', '%%');
    return _escape('"$quoted"');
  }
}
