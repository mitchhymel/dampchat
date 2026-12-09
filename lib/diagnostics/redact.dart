/// Strips things that could identify a person, or be their content, from a
/// line before it goes into the diagnostic log.
///
/// The log is only ever shared by the user, by hand, and they see it first,
/// but it should still be safe to paste into a public bug report. So user,
/// room and event IDs, aliases, emails, URLs, hostnames, IPs, tokens, device
/// IDs, home folder names and anything in double quotes (Flutter puts widget
/// text there, e.g. `Text("hello")`) are replaced with placeholders.
///
/// This is a safety net, not a guarantee: code that logs should still never
/// pass message text or names in the first place.
String redact(String input) {
  var s = input;
  for (final (pattern, replacement) in _rules) {
    s = s.replaceAllMapped(pattern, replacement);
  }
  return s;
}

/// The first line of [error]'s message, redacted and cut to [max]
/// characters. Later lines are often the data that failed to parse.
String summarizeError(Object error, {int max = 300}) {
  final text = error.toString().trim();
  final newline = text.indexOf('\n');
  var first = newline == -1 ? text : text.substring(0, newline);
  first = redact(first);
  if (first.length > max) first = '${first.substring(0, max)}…';
  final type = error.runtimeType.toString();
  // Most errors already start with their type ("FormatException: ...").
  return RegExp(r'^[A-Za-z_][\w<>, ]*:').hasMatch(first)
      ? first
      : '$type: $first';
}

/// [stack] redacted and cut to [maxFrames] frames.
String redactStack(StackTrace? stack, {int maxFrames = 40}) {
  if (stack == null) return '';
  final lines = stack
      .toString()
      .split('\n')
      .map((l) => l.trimRight())
      .where((l) => l.isNotEmpty)
      .toList();
  final kept = lines.take(maxFrames).map(redact).toList();
  if (lines.length > maxFrames) {
    kept.add('… ${lines.length - maxFrames} more frames');
  }
  return kept.join('\n');
}

String Function(Match) _const(String s) =>
    (_) => s;

final _rules = <(RegExp, String Function(Match))>[
  // Secrets first, before anything below rewrites part of them.
  (RegExp(r'Bearer\s+\S+', caseSensitive: false), _const('Bearer <token>')),
  (
    RegExp(r'(access_token|token|password|key)=[^&\s]+', caseSensitive: false),
    (m) => '${m[1]}=<redacted>',
  ),
  (RegExp(r'\bsy[tdu]_[A-Za-z0-9_]+'), _const('<token>')),
  (RegExp(r'mxc://\S+'), _const('mxc://<media>')),
  (
    RegExp(r'''\b(?:https?|wss?)://[^\s'"<>)\]]+''', caseSensitive: false),
    _url,
  ),
  (RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+'), _const('<email>')),
  // Matrix IDs with a server part: @user:server, !room:server, #alias:server,
  // $event:server (older rooms).
  (
    RegExp(
      r'(?<![\w])([@!#$+])[^\s:'
      "'"
      r'"<>,;()\[\]{}]+:[A-Za-z0-9.\-]+(?::\d+)?',
    ),
    (m) => '${m[1]}${_sigilNames[m[1]]}',
  ),
  // Event IDs and newer room IDs are a sigil and a hash, no server.
  (
    RegExp(r'(?<![\w])([$!])[A-Za-z0-9+/_\-]{20,}'),
    (m) => '${m[1]}${_sigilNames[m[1]]}',
  ),
  // Long opaque strings with digits and letters: keys, session IDs, hashes.
  (
    RegExp(
      r'(?=[A-Za-z0-9+/_=\-]*\d)(?=[A-Za-z0-9+/_=\-]*[A-Za-z])'
      r'[A-Za-z0-9+/_=\-]{32,}',
    ),
    _const('<redacted>'),
  ),
  (
    RegExp(r'''Failed host lookup: '[^']*'+'''),
    _const("Failed host lookup: '<host>'"),
  ),
  (RegExp(r'address = \S+'), _const('address = <host>')),
  (RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b'), _const('<ip>')),
  // Matrix device IDs are ten capital letters.
  (RegExp(r'\b[A-Z]{10}\b'), _const('<device>')),
  // Home folders carry the account name.
  (
    RegExp(r'([A-Za-z]:\\Users\\)[^\\/\s]+', caseSensitive: false),
    (m) => '${m[1]}<user>',
  ),
  (RegExp(r'(/home/|/Users/)[^/\s]+'), (m) => '${m[1]}<user>'),
  // Widget descriptions quote their text: Text("hi"), TextSpan("hi").
  (RegExp(r'"[^"\n]+"'), _const('"…"')),
];

/// URLs become `<url>`, except script files in web stack traces, which keep
/// their file name and line so the frame still means something.
String _url(Match m) {
  final code = RegExp(r'/([\w.\-]+\.(?:m?js|dart|wasm)(?::\d+)*)$')
      .firstMatch(m[0]!);
  return code == null ? '<url>' : '<url>/${code[1]}';
}

const _sigilNames = {
  '@': 'user',
  '!': 'room',
  '#': 'alias',
  r'$': 'event',
  '+': 'group',
};
