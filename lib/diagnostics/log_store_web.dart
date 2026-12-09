import 'dart:convert';

import 'package:web/web.dart' as web;

import 'crash_report.dart';

/// Web keeps the log in memory only (the page's tab is the session); the
/// last crash goes in localStorage so it survives a reload.
class LogStore {
  static const _lastCrashKey = 'dampchat.diagnostics.lastCrash';

  bool get persistent => false;
  String? get folder => null;

  Future<void> open({bool rotate = true}) async {}
  void rotate() {}
  void append(String text) {}
  Future<String> read() async => '';
  Future<int> size() async => 0;
  Future<void> clear() async {}

  CrashReport? readLastCrash() {
    try {
      final raw = web.window.localStorage.getItem(_lastCrashKey);
      return raw == null ? null : CrashReport.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  void writeLastCrash(CrashReport report) {
    try {
      web.window.localStorage.setItem(
        _lastCrashKey,
        jsonEncode(report.toJson()),
      );
    } catch (_) {}
  }

  void clearLastCrash() {
    try {
      web.window.localStorage.removeItem(_lastCrashKey);
    } catch (_) {}
  }

  List<CrashReport> takeNativeCrashes(String version) => const [];
}

String platformVersion() => '';
