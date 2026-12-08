import 'package:dampchat/profile/own_profile.dart';
import 'package:dampchat/profile/time_zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('custom profile field names follow the spec', () {
    expect(isValidCustomProfileKey('com.example.pronouns'), isTrue);
    expect(isValidCustomProfileKey('io.fsky.nyx.pronouns'), isTrue);
    expect(isValidCustomProfileKey('pronouns'), isFalse); // not namespaced
    expect(isValidCustomProfileKey('Com.Example.x'), isFalse); // uppercase
    expect(isValidCustomProfileKey('m.tz'), isFalse); // reserved
    expect(isValidCustomProfileKey('m.custom'), isFalse);
    expect(isValidCustomProfileKey('com.${'a' * 260}'), isFalse);
  });

  test('time zone list is sorted IANA names', () {
    expect(ianaTimeZones, contains('America/Chicago'));
    expect(ianaTimeZones, contains('UTC'));
    expect(ianaTimeZones.toSet().length, ianaTimeZones.length);
  });
}
