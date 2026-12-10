import 'package:dampchat/home/startup_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('startup choice round-trips through its stored form', () {
    for (final choice in const [
      StartWhereLeftOff(),
      StartInSpace(null),
      StartInSpace('!space:example.org'),
    ]) {
      expect(StartupPrefs.decode(StartupPrefs.encode(choice)), choice);
    }
  });

  test('nothing stored means where I left off', () {
    expect(StartupPrefs.decode(null), const StartWhereLeftOff());
    expect(StartupPrefs.decode(''), const StartInSpace(null));
  });
}
