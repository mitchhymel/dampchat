import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// One settings store for both shared_preferences APIs on Windows and Linux.
///
/// The stock Windows and Linux plugins keep `SharedPreferences` and
/// `SharedPreferencesAsync` in the same file (shared_preferences.json in the
/// app support folder) but each API holds its own copy in memory and writes
/// that whole copy back on every change. So a change made through one API
/// silently wiped anything saved through the other since launch: turning on
/// Close to system tray (SharedPreferences) was undone by the next draft,
/// theme or sidebar save (SharedPreferencesAsync), and the reverse. They also
/// write the file in place, so a crash or power cut mid-write could leave it
/// cut short, and then every setting was lost.
///
/// This replaces both with one in-memory map over the same file, with the
/// same keys and format, so existing settings carry over untouched. Writes are
/// queued one at a time and go to a temporary file that then replaces the
/// real one; the previous file is kept as .bak and read if the main one is
/// missing or damaged.
class DesktopPrefsFile {
  DesktopPrefsFile(this._path);

  final Future<String?> _path;
  Future<Map<String, Object>>? _loaded;
  bool _dirty = false;
  Future<void>? _writing;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Puts this store behind both shared_preferences APIs. Call first thing
  /// in main, before anything reads a setting.
  static void register() {
    if (!supported) return;
    final file = DesktopPrefsFile(_defaultPath());
    SharedPreferencesStorePlatform.instance = DesktopPrefsStore(file);
    SharedPreferencesAsyncPlatform.instance = DesktopPrefsAsyncStore(file);
  }

  /// Same file the stock plugins use, so nothing has to move.
  static Future<String?> _defaultPath() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return '${dir.path}${Platform.pathSeparator}shared_preferences.json';
    } catch (e, s) {
      Logs().w('Could not find the settings folder', e, s);
      return null;
    }
  }

  Future<Map<String, Object>> get map => _loaded ??= _load();

  Future<Map<String, Object>> _load() async {
    final path = await _path;
    if (path == null) return {};
    for (final candidate in [path, '$path.bak', '$path.tmp']) {
      final values = await _read(File(candidate));
      if (values == null) continue;
      if (candidate != path) {
        Logs().w('Settings file was missing or damaged; using $candidate');
      }
      return values;
    }
    return {};
  }

  static Future<Map<String, Object>?> _read(File file) async {
    try {
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      if (text.trim().isEmpty) return null;
      final data = jsonDecode(text);
      if (data is! Map) return null;
      return {
        for (final MapEntry(:key, :value) in data.entries)
          if (key is String && value != null)
            key: value is List
                ? value.cast<String>().toList()
                : value as Object,
      };
    } catch (e) {
      Logs().w('Could not read settings from ${file.path}', e);
      return null;
    }
  }

  /// Saves the map. Completes once the latest values are on disk.
  Future<void> save() {
    _dirty = true;
    return _writing ??= _writeLoop();
  }

  Future<void> _writeLoop() async {
    try {
      final path = await _path;
      if (path == null) return;
      while (_dirty) {
        _dirty = false;
        await _write(path, jsonEncode(await map));
      }
    } catch (e, s) {
      Logs().w('Could not save settings', e, s);
    } finally {
      _writing = null;
    }
  }

  static Future<void> _write(String path, String json) async {
    final main = File(path);
    final tmp = File('$path.tmp');
    final bak = File('$path.bak');
    await main.parent.create(recursive: true);
    await tmp.writeAsString(json, flush: true);
    // Antivirus or search indexing can hold the file open for a moment on
    // Windows, so a failed swap is retried before falling back.
    for (var attempt = 0; ; attempt++) {
      try {
        if (await main.exists()) await main.rename(bak.path);
        await tmp.rename(main.path);
        return;
      } on FileSystemException {
        if (attempt >= 4) break;
        await Future<void>.delayed(Duration(milliseconds: 50 << attempt));
      }
    }
    await main.writeAsString(json, flush: true);
  }
}

/// The legacy `SharedPreferences` API (keys arrive with their "flutter."
/// prefix).
class DesktopPrefsStore extends SharedPreferencesStorePlatform {
  DesktopPrefsStore(this._file);

  final DesktopPrefsFile _file;

  @override
  Future<bool> remove(String key) async {
    final map = await _file.map;
    if (map.remove(key) != null) await _file.save();
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final map = await _file.map;
    map[key] = value is List ? List<String>.of(value.cast<String>()) : value;
    await _file.save();
    return true;
  }

  @override
  Future<bool> clear() => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: 'flutter.')),
  );

  @override
  // ignore: deprecated_member_use
  Future<bool> clearWithPrefix(String prefix) => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: prefix)),
  );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final map = await _file.map;
    final filter = parameters.filter;
    map.removeWhere(
      (key, _) =>
          key.startsWith(filter.prefix) &&
          (filter.allowList?.contains(key) ?? true),
    );
    await _file.save();
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: 'flutter.')),
  );

  @override
  // ignore: deprecated_member_use
  Future<Map<String, Object>> getAllWithPrefix(String prefix) =>
      getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: prefix)),
      );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final map = await _file.map;
    final filter = parameters.filter;
    return {
      for (final MapEntry(:key, :value) in map.entries)
        if (key.startsWith(filter.prefix) &&
            (filter.allowList?.contains(key) ?? true))
          key: value is List ? List<String>.of(value.cast<String>()) : value,
    };
  }
}

/// The `SharedPreferencesAsync` API (keys are stored as given).
base class DesktopPrefsAsyncStore extends SharedPreferencesAsyncPlatform {
  DesktopPrefsAsyncStore(this._file);

  final DesktopPrefsFile _file;

  Future<void> _set(String key, Object value) async {
    (await _file.map)[key] = value;
    await _file.save();
  }

  Future<T?> _get<T>(String key) async => (await _file.map)[key] as T?;

  @override
  Future<void> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) => _set(key, value);

  @override
  Future<void> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) => _set(key, value);

  @override
  Future<void> setDouble(
    String key,
    double value,
    SharedPreferencesOptions options,
  ) => _set(key, value);

  @override
  Future<void> setInt(
    String key,
    int value,
    SharedPreferencesOptions options,
  ) => _set(key, value);

  @override
  Future<void> setStringList(
    String key,
    List<String> value,
    SharedPreferencesOptions options,
  ) => _set(key, List<String>.of(value));

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) =>
      _get<String>(key);

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) =>
      _get<bool>(key);

  @override
  Future<double?> getDouble(String key, SharedPreferencesOptions options) =>
      _get<double>(key);

  @override
  Future<int?> getInt(String key, SharedPreferencesOptions options) =>
      _get<int>(key);

  @override
  Future<List<String>?> getStringList(
    String key,
    SharedPreferencesOptions options,
  ) async => (await _get<List<String>>(key))?.toList();

  @override
  Future<void> clear(
    ClearPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final allow = parameters.filter.allowList;
    (await _file.map).removeWhere((key, _) => allow?.contains(key) ?? true);
    await _file.save();
  }

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final allow = parameters.filter.allowList;
    return {
      for (final MapEntry(:key, :value) in (await _file.map).entries)
        if (allow?.contains(key) ?? true)
          key: value is List ? List<String>.of(value.cast<String>()) : value,
    };
  }

  @override
  Future<Set<String>> getKeys(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async => (await getPreferences(parameters, options)).keys.toSet();
}
