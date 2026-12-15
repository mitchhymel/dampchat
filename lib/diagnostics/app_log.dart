import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crash_report.dart';
import 'log_store.dart';
import 'media_activity.dart';
import 'redact.dart';

/// dampchat's on-device diagnostic log.
///
/// Nothing here ever leaves the device on its own: there is no upload, no
/// telemetry. The user can read the log in Settings › Diagnostics and copy
/// or save it if they choose to send it with a bug report.
///
/// What goes in:
/// - Warnings and errors (info too) from the Matrix SDK's `Logs()`, which is
///   also what dampchat's own code logs through. Debug lines only with
///   "Detailed logging" on.
/// - Uncaught Dart errors and Flutter framework errors, with stack traces.
///   The latest one is also kept as the "last crash".
/// - App start, foreground/background, sign in/out.
/// - Native crashes the Android and Windows runners noted on the way down,
///   picked up on the next start.
///
/// Every line passes through [redact], which strips IDs, URLs, tokens,
/// emails and quoted text, so message content and who you talk to stay out.
class AppLog extends ChangeNotifier {
  AppLog._();
  static final instance = AppLog._();

  static const _enabledKey = 'diagnostics.enabled';
  static const _verboseKey = 'diagnostics.verbose';

  /// Lines kept in memory for this run (the file keeps more).
  static const _memoryLines = 2000;

  final _store = LogStore();
  final _recent = ListQueue<String>();
  bool _started = false;
  bool _enabled = true;
  bool _verbose = false;
  String _version = '';
  CrashReport? _lastCrash;
  AppLifecycleListener? _lifecycle;

  /// Whether the log is written to a file (off: memory only, still shown in
  /// Settings for this run, and crashes are still recorded).
  bool get enabled => _enabled;

  /// Whether debug-level SDK lines are logged too.
  bool get verbose => _verbose;

  /// "1.5.1 (build 492616)".
  String get version => _version;

  CrashReport? get lastCrash => _lastCrash;

  /// Whether the log survives a restart (false on web).
  bool get persistent => _store.persistent;

  /// Folder holding the log files, or null on web.
  String? get folder => _store.folder;

  /// This run's lines, oldest first.
  List<String> get recentLines => List.unmodifiable(_recent);

  /// Hooks up error capture and opens the log. Call once, first thing in
  /// `main` after `WidgetsFlutterBinding.ensureInitialized()`, so errors
  /// during startup are caught too. [background] is the headless push
  /// start on Android: it appends but leaves rotation to the app.
  static Future<void> start({bool background = false}) =>
      instance._start(background: background);

  Future<void> _start({required bool background}) async {
    if (_started) return;
    _started = true;
    _hookErrors();
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_enabledKey) ?? true;
      _verbose = prefs.getBool(_verboseKey) ?? false;
    } catch (_) {}
    try {
      final info = await PackageInfo.fromPlatform();
      _version = info.buildNumber.isEmpty
          ? info.version
          : '${info.version} (build ${info.buildNumber})';
    } catch (_) {}
    try {
      await _store.open(rotate: !background);
    } catch (_) {
      // No support folder (shouldn't happen): keep logging to memory.
    }
    _lastCrash = _store.readLastCrash();
    for (final report in _store.takeNativeCrashes(_version)) {
      _write(
        'E',
        'Previous run crashed: ${report.kindLabel}: '
            '${report.summary}${report.stack.isEmpty ? '' : '\n${report.stack}'}',
        time: report.time,
      );
      _setLastCrash(report);
    }
    info(
      '${background ? 'Started in background' : 'Started'} dampchat $_version '
      'on ${_platformName()}',
    );
    if (!background) {
      MediaActivity.instance.logging = true;
      _lifecycle = AppLifecycleListener(
        onStateChange: (state) => info('App ${state.name}'),
      );
    }
  }

  /// Runs [body] (the whole of `main`) in a zone that records uncaught
  /// errors. Native platforms also report those to
  /// `PlatformDispatcher.onError`, but web doesn't, so the zone is what
  /// catches them there. Call `WidgetsFlutterBinding.ensureInitialized()`
  /// inside [body], so the binding lives in the same zone.
  static Future<void> runGuarded(Future<void> Function() body) {
    final done = Completer<void>();
    runZonedGuarded(
      () async {
        await body();
        if (!done.isCompleted) done.complete();
      },
      (error, stack) {
        try {
          instance._recordCrash('dart', error, stack);
        } catch (_) {}
        // Still show it in the console / debugger output.
        debugPrint('Uncaught error: $error\n$stack');
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future;
  }

  /// Logs sign in and sign out (never who).
  void watchClient(Client client) {
    client.onLoginStateChanged.stream.listen((state) {
      info(switch (state) {
        LoginState.loggedIn => 'Signed in',
        LoginState.loggedOut => 'Signed out',
        LoginState.softLoggedOut => 'Session expired (soft logout)',
      });
    });
  }

  void _hookErrors() {
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      try {
        _recordCrash(
          'flutter',
          details.exception,
          details.stack,
          context: _describeContext(details),
          library: details.library,
        );
      } catch (_) {}
      previousFlutter?.call(details);
    };

    final dispatcher = PlatformDispatcher.instance;
    final previousPlatform = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      try {
        _recordCrash('dart', error, stack);
      } catch (_) {}
      // false: also let the engine print it as before.
      return previousPlatform?.call(error, stack) ?? false;
    };

    Logs().onLog = _onSdkLog;
  }

  /// "while building MessageBubble" without the widget's properties, which
  /// can hold message text.
  String _describeContext(FlutterErrorDetails details) {
    final context = details.context?.toDescription() ?? '';
    final cut = context.indexOf(RegExp(r'[("\n]'));
    final short = (cut == -1 ? context : context.substring(0, cut)).trim();
    return redact(short.length > 120 ? short.substring(0, 120) : short);
  }

  void _onSdkLog(LogEvent event) {
    final threshold = _verbose ? Level.debug : Level.info;
    if (event.level.index > threshold.index) return;
    final level = switch (event.level) {
      Level.wtf || Level.error => 'E',
      Level.warning => 'W',
      Level.info => 'I',
      _ => 'D',
    };
    final b = StringBuffer(redact(_cut(event.title, 300)));
    final e = event.exception;
    if (e != null) b.write(' - ${summarizeError(e)}');
    if (event.stackTrace != null && (level == 'E' || level == 'W')) {
      b.write('\n${redactStack(event.stackTrace, maxFrames: 15)}');
    }
    _write(level, b.toString());
  }

  void info(String message) => _write('I', redact(message));
  void warn(String message, [Object? error, StackTrace? stack]) =>
      _write('W', _withError(message, error, stack));
  void error(String message, [Object? error, StackTrace? stack]) =>
      _write('E', _withError(message, error, stack));

  String _withError(String message, Object? error, StackTrace? stack) {
    final b = StringBuffer(redact(message));
    if (error != null) b.write(' - ${summarizeError(error)}');
    if (stack != null) b.write('\n${redactStack(stack, maxFrames: 20)}');
    return b.toString();
  }

  void _recordCrash(
    String kind,
    Object error,
    StackTrace? stack, {
    String context = '',
    String? library,
  }) {
    final report = CrashReport(
      time: DateTime.now(),
      kind: kind,
      version: _version,
      summary: summarizeError(error),
      stack: redactStack(stack, maxFrames: 60),
      context: [
        if (library != null && library.isNotEmpty) library,
        if (context.isNotEmpty) context,
      ].join(', '),
    );
    _write(
      'E',
      '${report.kindLabel}: ${report.summary}'
          '${report.context.isEmpty ? '' : ' (${report.context})'}'
          '${report.stack.isEmpty ? '' : '\n${report.stack}'}',
    );
    _setLastCrash(report);
  }

  void _setLastCrash(CrashReport report) {
    // Keep the newest: a native crash note is older than this run's errors.
    final current = _lastCrash;
    if (current != null && current.time.isAfter(report.time)) return;
    _lastCrash = report;
    _store.writeLastCrash(report);
    _notifySoon();
  }

  void _write(String level, String message, {DateTime? time}) {
    final t = time ?? DateTime.now();
    final lines = message.split('\n');
    final text = StringBuffer('${_stamp(t)} $level ${lines.first}\n');
    for (final l in lines.skip(1)) {
      text.write('    $l\n');
    }
    final entry = text.toString();
    _recent.add(entry.trimRight());
    while (_recent.length > _memoryLines) {
      _recent.removeFirst();
    }
    if (_enabled) {
      _store.append(entry);
      if (++_writesSinceRotate >= 200) {
        _writesSinceRotate = 0;
        try {
          _store.rotate();
        } catch (_) {}
      }
    }
    _notifySoon();
  }

  int _writesSinceRotate = 0;
  bool _notifyQueued = false;

  /// Listeners (the Settings page) update at most once a frame-ish, and
  /// never synchronously from inside a build that just threw.
  void _notifySoon() {
    if (_notifyQueued) return;
    _notifyQueued = true;
    Timer(const Duration(milliseconds: 250), () {
      _notifyQueued = false;
      notifyListeners();
    });
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    (await SharedPreferences.getInstance()).setBool(_enabledKey, value);
    if (!value) await _store.clear();
    info(value ? 'Diagnostic log turned on' : 'Diagnostic log turned off');
    notifyListeners();
  }

  Future<void> setVerbose(bool value) async {
    _verbose = value;
    (await SharedPreferences.getInstance()).setBool(_verboseKey, value);
    info(value ? 'Detailed logging on' : 'Detailed logging off');
    notifyListeners();
  }

  /// The saved log (oldest first), or this run's lines where nothing is
  /// saved (web, or logging turned off).
  Future<String> readAll() async {
    final saved = _enabled ? await _store.read() : '';
    return saved.isNotEmpty ? saved : '${_recent.join('\n')}\n';
  }

  Future<int> savedSize() => _store.size();

  Future<void> clearLog() async {
    await _store.clear();
    _recent.clear();
    info('Log cleared');
    notifyListeners();
  }

  void clearLastCrash() {
    _lastCrash = null;
    _store.clearLastCrash();
    notifyListeners();
  }

  /// Everything a bug report needs, as plain text: what's running where,
  /// the last crash and the log.
  Future<String> buildReport() async {
    final b = StringBuffer()
      ..writeln('dampchat diagnostic report')
      ..writeln('Version: $_version')
      ..writeln('Platform: ${_platformName()}')
      ..writeln('Created: ${DateTime.now()} (UTC${_offset(DateTime.now())})')
      ..writeln()
      ..writeln('== Last crash ==')
      ..writeln(_lastCrash?.toText() ?? 'None recorded')
      ..writeln()
      ..writeln('== Log ==')
      ..write(await readAll());
    return b.toString();
  }

  /// Test hook: feeds a line through the same path as the SDK.
  @visibleForTesting
  void debugLogSdk(LogEvent event) => _onSdkLog(event);

  @visibleForTesting
  void debugRecordCrash(String kind, Object error, StackTrace? stack) =>
      _recordCrash(kind, error, stack);

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }
}

String _cut(String s, int max) =>
    s.length > max ? '${s.substring(0, max)}…' : s;

String _two(int n) => n.toString().padLeft(2, '0');

/// Local time, so it matches what the user remembers ("it broke at 3pm").
String _stamp(DateTime t) =>
    '${t.year}-${_two(t.month)}-${_two(t.day)} '
    '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}.'
    '${t.millisecond.toString().padLeft(3, '0')}';

String _offset(DateTime t) {
  final o = t.timeZoneOffset;
  final sign = o.isNegative ? '-' : '+';
  final m = o.inMinutes.abs();
  return '$sign${_two(m ~/ 60)}:${_two(m % 60)}';
}

String _platformName() {
  if (kIsWeb) return 'web';
  return '${defaultTargetPlatform.name} ${platformVersion()}'.trim();
}
