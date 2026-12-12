import 'package:dampchat/diagnostics/crash_report.dart';
import 'package:dampchat/diagnostics/log_store_io.dart';
import 'package:dampchat/diagnostics/redact.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('redact', () {
    test('Matrix IDs', () {
      expect(
        redact('Could not load @alice:example.org in !abc123:matrix.org'),
        'Could not load @user in !room',
      );
      expect(redact('Joined #dampchat:matrix.org'), 'Joined #alias');
      expect(
        redact(r'Event $Abcdefghijklmnopqrstuvwxyz0123456789_-ABCDE failed'),
        r'Event $event failed',
      );
      expect(redact(r'Old event $1234abcd:example.org'), r'Old event $event');
    });

    test('URLs, emails, hosts and IPs', () {
      expect(
        redact(
          'GET https://matrix.example.org/_matrix/client/v3/sync?since=s1 failed',
        ),
        'GET <url> failed',
      );
      expect(
        redact('at Object.wrap (http://localhost:8765/main.dart.js:7838:47)'),
        'at Object.wrap (<url>/main.dart.js:7838:47)',
      );
      expect(redact('mxc://example.org/AbCdEf'), 'mxc://<media>');
      expect(redact('Login as bob@example.com'), 'Login as <email>');
      expect(
        redact("SocketException: Failed host lookup: 'matrix.example.org'"),
        "SocketException: Failed host lookup: '<host>'",
      );
      expect(redact('connect to 192.168.1.20:8448'), 'connect to <ip>');
    });

    test('tokens, keys and device IDs', () {
      expect(
        redact('Authorization: Bearer syt_abc_def'),
        'Authorization: Bearer <token>',
      );
      expect(redact('token syt_YWxpY2U_abcdef_123'), 'token <token>');
      expect(redact('?access_token=xyz&x=1'), '?access_token=<redacted>&x=1');
      expect(
        redact('session 3Ab9fK2lmN8qR4tUvW1xYz0aBcDeFgHiJk5L'),
        'session <redacted>',
      );
      expect(redact('device ABCDEFGHIJ verified'), 'device <device> verified');
    });

    test('quoted widget text and home folders', () {
      expect(redact('building Text("secret message")'), 'building Text("…")');
      expect(
        redact(r'C:\Users\Mitch\Pictures\cat.png'),
        r'C:\Users\<user>\Pictures\cat.png',
      );
      expect(redact('/home/mitch/x.log'), '/home/<user>/x.log');
    });

    test('leaves stack frames and type errors readable', () {
      const frame =
          '#0      MessageBubble.build (package:dampchat/messages/bubble.dart:120:7)';
      expect(redact(frame), frame);
      const typeError =
          "type 'Null' is not a subtype of type 'String' in type cast";
      expect(redact(typeError), typeError);
    });
  });

  test('summarizeError keeps the first line only', () {
    final e = FormatException('Unexpected character', 'hello private text', 3);
    final s = summarizeError(e);
    expect(s, startsWith('FormatException: Unexpected character'));
    expect(s, isNot(contains('private')));
  });

  test('parseNativeCrash reads the Windows recorder format', () {
    final r = parseNativeCrash(
      'kind=windows-native\n'
          'time=1765300000000\n'
          'code=0xC0000005\n'
          r'module=C:\Users\mitch\AppData\Local\dampchat\flutter_webrtc_plugin.dll'
          '\n---\n'
          'flutter_webrtc_plugin.dll+0x1234\n'
          'KERNEL32.DLL+0x17614\n',
      '1.5.1',
    )!;
    expect(r.kind, 'windows-native');
    expect(r.summary, contains('access violation'));
    expect(r.summary, contains(r'C:\Users\<user>'));
    expect(r.stack.split('\n'), hasLength(2));
    expect(r.isNative, isTrue);
  });

  test('parseNativeCrash uses the crashed build and driver details', () {
    final r = parseNativeCrash(
      'kind=windows-native\n'
          'time=1765300000000\n'
          'code=0xC0000005\n'
          'version=1.14.2+0\n'
          'module=nvwgf2umx.dll+0x31d712\n'
          'module_version=32.0.15.6094\n'
          'thread=other\n'
          'power=display off 42s before\n'
          '---\n'
          'nvwgf2umx.dll+0x31d712\n',
      '1.14.0 (build 496489)',
    )!;
    expect(r.version, '1.14.2 (build 0)');
    expect(r.summary, contains('(32.0.15.6094)'));
    expect(r.context, contains('background thread'));
    expect(r.context, contains('display off 42s before'));
  });

  test('parseNativeCrash falls back to the reading build', () {
    final r = parseNativeCrash(
      'kind=windows-native\ntime=1765300000000\ncode=0xC0000005\n---\n',
      '1.5.1',
    )!;
    expect(r.version, '1.5.1');
    expect(r.context, isEmpty);
  });

  test('CrashReport round-trips through JSON', () {
    final r = CrashReport(
      time: DateTime.utc(2026, 12, 9, 18),
      kind: 'flutter',
      version: '1.5.1',
      summary: 'Oops',
      stack: '#0 main',
      context: 'while building X',
    );
    final back = CrashReport.fromJson(r.toJson())!;
    expect(back.toText(), r.toText());
  });
}
