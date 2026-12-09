/// The last crash or uncaught error dampchat saw, kept on the device so it
/// can be shown in Settings › Diagnostics after a restart.
class CrashReport {
  final DateTime time;

  /// Where it came from: `dart` (uncaught async error), `flutter` (error
  /// while building, laying out or painting), `android` (Java/Kotlin
  /// exception that killed the app), `android-native`, `android-anr`
  /// (app not responding) or `windows-native`.
  final String kind;

  /// The dampchat version that crashed, e.g. "1.5.1 (build 492616)".
  final String version;

  /// One redacted line: the error type and message.
  final String summary;

  /// Redacted stack trace, may be empty.
  final String stack;

  /// Flutter's context, e.g. "while building MessageBubble". May be empty.
  final String context;

  const CrashReport({
    required this.time,
    required this.kind,
    required this.version,
    required this.summary,
    this.stack = '',
    this.context = '',
  });

  /// Native crashes kill the app; Dart and Flutter errors usually don't,
  /// but leave part of the screen broken.
  bool get isNative => kind != 'dart' && kind != 'flutter';

  String get kindLabel => switch (kind) {
    'dart' => 'Uncaught Dart error',
    'flutter' => 'Flutter framework error',
    'android' => 'Android crash (Java/Kotlin)',
    'android-native' => 'Android native crash',
    'android-anr' => 'App not responding (Android)',
    'windows-native' => 'Windows native crash',
    _ => kind,
  };

  Map<String, Object?> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'kind': kind,
    'version': version,
    'summary': summary,
    'stack': stack,
    'context': context,
  };

  static CrashReport? fromJson(Object? json) {
    if (json is! Map) return null;
    final time = DateTime.tryParse(json['time'] as String? ?? '');
    if (time == null) return null;
    return CrashReport(
      time: time.toLocal(),
      kind: json['kind'] as String? ?? 'dart',
      version: json['version'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      stack: json['stack'] as String? ?? '',
      context: json['context'] as String? ?? '',
    );
  }

  /// Plain text for copying into a bug report.
  String toText() {
    final b = StringBuffer()
      ..writeln('$kindLabel at ${time.toLocal()}')
      ..writeln('Version: $version');
    if (context.isNotEmpty) b.writeln('Context: $context');
    b.writeln(summary);
    if (stack.isNotEmpty) b.writeln(stack);
    return b.toString().trimRight();
  }
}
