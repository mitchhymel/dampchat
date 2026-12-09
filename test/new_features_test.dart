import 'package:dampchat/auth/register_page.dart';
import 'package:dampchat/auth/uia.dart';
import 'package:dampchat/encryption/sessions.dart';
import 'package:dampchat/moderation/report.dart';
import 'package:dampchat/rooms/knocks.dart';
import 'package:dampchat/rooms/room_upgrade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('report reason joins category and details', () {
    expect(reportReasonText('Spam', ''), 'Spam');
    expect(reportReasonText('Spam', ' buy now '), 'Spam: buy now');
    expect(reportReasonText(null, ' hi '), 'hi');
  });

  test('UIA prefers stages the app can do itself', () {
    expect(pickStage({'m.login.recaptcha', 'm.login.dummy'}), 'm.login.dummy');
    expect(
      pickStage({'m.login.email.identity', 'm.login.terms'}),
      'm.login.terms',
    );
    expect(
      pickStage({'m.login.msisdn', 'm.login.recaptcha'}),
      'm.login.recaptcha',
    );
  });

  test('UIA fallback URL', () {
    expect(
      uiaFallbackUri(
        Uri.parse('https://hs.example/'),
        'm.login.recaptcha',
        'abc',
      ).toString(),
      'https://hs.example/_matrix/client/v3/auth/m.login.recaptcha/fallback/web?session=abc',
    );
  });

  test('terms policies are read from the stage params', () {
    final policies = termsPolicies({
      'policies': {
        'privacy': {
          'version': '1',
          'en': {'name': 'Privacy', 'url': 'https://hs.example/privacy'},
        },
      },
    });
    expect(policies.single.$1, 'Privacy');
    expect(policies.single.$2.host, 'hs.example');
  });

  test('room versions sort numerically', () {
    final v = ['9', '10', '1', '12']..sort(compareRoomVersions);
    expect(v, ['1', '9', '10', '12']);
  });

  test('knockable join rules', () {
    expect(isKnockable('knock'), isTrue);
    expect(isKnockable('knock_restricted'), isTrue);
    expect(isKnockable('public'), isFalse);
  });

  test('last seen text', () {
    final now = DateTime(2026, 1, 2, 12);
    expect(
      lastSeenText(now.subtract(const Duration(minutes: 2)), now: now),
      'Active now',
    );
    expect(
      lastSeenText(now.subtract(const Duration(hours: 3)), now: now),
      'Active 3 hours ago',
    );
    expect(lastSeenText(null), 'Last activity unknown');
  });

  test('username checks', () {
    expect(usernameProblem('alice'), isNull);
    expect(usernameProblem('@alice'), isNotNull);
    expect(usernameProblem('alice:hs.org'), isNotNull);
    expect(usernameProblem('Alice'), isNotNull);
    expect(usernameProblem(''), isNotNull);
  });
}
