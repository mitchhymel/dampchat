import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'crash_report.dart';
import 'redact.dart';

/// The log lives in `<app support>/logs/dampchat.log`. When it passes
/// [maxBytes] it becomes `dampchat.1.log` (replacing the older one) and a new
/// file starts, so the log never takes more than about twice that.
class LogStore {
  static const maxBytes = 512 * 1024;

  Directory? _dir;
  File? _current;

  /// Whether lines are written anywhere but memory.
  bool get persistent => _current != null;

  Future<void> open({bool rotate = true}) async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'logs'));
    await dir.create(recursive: true);
    _dir = dir;
    _current = File(p.join(dir.path, 'dampchat.log'));
    if (rotate) this.rotate();
  }

  /// Folder shown to the user so they can find the files themselves.
  String? get folder => _dir?.path;

  File? get _old =>
      _dir == null ? null : File(p.join(_dir!.path, 'dampchat.1.log'));
  File? get _lastCrashFile =>
      _dir == null ? null : File(p.join(_dir!.path, 'last_crash.json'));

  void rotate() {
    final current = _current;
    if (current == null || !current.existsSync()) return;
    if (current.lengthSync() < maxBytes) return;
    final old = _old!;
    if (old.existsSync()) old.deleteSync();
    current.renameSync(old.path);
  }

  /// Appends synchronously, so a line written just before a crash isn't lost
  /// in a buffer.
  void append(String text) {
    try {
      _current?.writeAsStringSync(text, mode: FileMode.append, flush: true);
    } catch (_) {
      // A full disk or a locked file must never take the app down with it.
    }
  }

  /// Everything kept, oldest first.
  Future<String> read() async {
    final parts = <String>[];
    for (final f in [_old, _current]) {
      if (f != null && await f.exists()) {
        parts.add(
          await f.readAsString(encoding: const Utf8Codec(allowMalformed: true)),
        );
      }
    }
    return parts.join();
  }

  Future<int> size() async {
    var total = 0;
    for (final f in [_old, _current]) {
      if (f != null && await f.exists()) total += await f.length();
    }
    return total;
  }

  Future<void> clear() async {
    for (final f in [_old, _current]) {
      if (f != null && await f.exists()) await f.delete();
    }
  }

  CrashReport? readLastCrash() {
    try {
      final f = _lastCrashFile;
      if (f == null || !f.existsSync()) return null;
      return CrashReport.fromJson(jsonDecode(f.readAsStringSync()));
    } catch (_) {
      return null;
    }
  }

  void writeLastCrash(CrashReport report) {
    try {
      _lastCrashFile?.writeAsStringSync(
        jsonEncode(report.toJson()),
        flush: true,
      );
    } catch (_) {}
  }

  void clearLastCrash() {
    try {
      final f = _lastCrashFile;
      if (f != null && f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  /// Crash notes the native side wrote while the app was going down
  /// (Android: MainActivity's CrashRecorder, Windows: crash_recorder.cpp).
  /// Each is read once and deleted.
  List<CrashReport> takeNativeCrashes(String version) {
    final files = <File>[
      if (_dir != null) File(p.join(_dir!.path, 'native_crash.txt')),
      if (Platform.isWindows && Platform.environment['LOCALAPPDATA'] != null)
        File(
          p.join(
            Platform.environment['LOCALAPPDATA']!,
            'dampchat',
            'native_crash.txt',
          ),
        ),
    ];
    final reports = <CrashReport>[];
    for (final f in files) {
      try {
        if (!f.existsSync()) continue;
        final text = f.readAsStringSync(
          encoding: const Utf8Codec(allowMalformed: true),
        );
        f.deleteSync();
        final report = parseNativeCrash(text, version);
        if (report != null) reports.add(report);
      } catch (_) {}
    }
    return reports;
  }
}

/// Reads the `key=value` header, a `---` line and the stack that the native
/// crash recorders write.
CrashReport? parseNativeCrash(String text, String version) {
  final lines = const LineSplitter().convert(text);
  final fields = <String, String>{};
  var i = 0;
  for (; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim() == '---') {
      i++;
      break;
    }
    final eq = line.indexOf('=');
    if (eq > 0) fields[line.substring(0, eq)] = line.substring(eq + 1);
  }
  final stackLines = lines.skip(i).where((l) => l.trim().isNotEmpty).toList();
  final ms = int.tryParse(fields['time'] ?? '');
  if (ms == null) return null;
  var summary = fields['summary'] ?? '';
  final code = fields['code'];
  if (code != null) {
    final name =
        _windowsExceptionNames[code.toUpperCase().replaceFirst('0X', '0x')];
    summary = [
      code == 'ABORT'
          ? 'abort() called'
          : 'Exception $code${name == null ? '' : ' ($name)'}',
      if (fields['module'] != null) 'in ${fields['module']}',
      if (fields['module_version'] != null) '(${fields['module_version']})',
      if (summary.isNotEmpty) summary,
    ].join(' ');
  }
  // Windows: which thread, and the last sleep/wake or display change.
  final context = [
    if (fields['thread'] == 'main') 'on the window thread',
    if (fields['thread'] == 'other') 'on a background thread',
    if (fields['power'] != null) 'last power event: ${fields['power']}',
  ].join(', ');
  const maxFrames = 60;
  return CrashReport(
    time: DateTime.fromMillisecondsSinceEpoch(ms),
    kind: fields['kind'] ?? 'native',
    // The recorder writes the build that crashed; older ones didn't, and
    // then it's the build reading the note, which may be a newer one.
    version: _crashedVersion(fields['version']) ?? version,
    context: redact(context),
    summary: redact(summary.length > 400 ? summary.substring(0, 400) : summary),
    stack: [
      ...stackLines.take(maxFrames).map(redact),
      if (stackLines.length > maxFrames)
        '… ${stackLines.length - maxFrames} more lines',
    ].join('\n'),
  );
}

/// "1.14.0+496489" (Flutter's version string) as "1.14.0 (build 496489)".
String? _crashedVersion(String? raw) {
  final v = raw?.trim();
  if (v == null || v.isEmpty) return null;
  final plus = v.indexOf('+');
  if (plus < 0) return v;
  return '${v.substring(0, plus)} (build ${v.substring(plus + 1)})';
}

const _windowsExceptionNames = {
  '0xC0000005': 'access violation',
  '0xC00000FD': 'stack overflow',
  '0xC0000409': 'stack buffer overrun',
  '0xC000001D': 'illegal instruction',
  '0xC0000094': 'integer divide by zero',
  '0xC0000374': 'heap corruption',
  '0xC0000602': 'fail fast',
  '0x80000003': 'breakpoint',
  '0xE06D7363': 'C++ exception',
};

/// e.g. "10.0.26100" on Windows, the Android or iOS release elsewhere.
String platformVersion() {
  try {
    return redact(Platform.operatingSystemVersion);
  } catch (_) {
    return '';
  }
}
