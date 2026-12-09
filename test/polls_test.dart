import 'package:dampchat/messages/polls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tallyPoll counts each voter once per answer', () {
    final counts = tallyPoll(
      {
        '@a:x': {'1'},
        '@b:x': {'1', '2'},
        '@c:x': {'2'},
      },
      ['1', '2', '3'],
      2,
    );
    expect(counts, {'1': 2, '2': 2, '3': 0});
  });

  test('tallyPoll drops unknown answers and extra picks', () {
    final counts = tallyPoll(
      {
        '@a:x': {'nope', '1', '2'},
      },
      ['1', '2'],
      1,
    );
    expect(counts.values.reduce((a, b) => a + b), 1);
    expect(counts['nope'], isNull);
  });
}
