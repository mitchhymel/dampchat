import 'dart:math';

import 'package:dampchat/rooms/space_children.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool between(String k, String? lo, String? hi) =>
      isValidSpaceOrder(k) &&
      (lo == null || k.compareTo(lo) > 0) &&
      (hi == null || k.compareTo(hi) < 0);

  test('orderBetween sorts strictly between its bounds', () {
    const cases = [
      (null, null),
      ('a', null),
      (null, 'a'),
      ('a', 'b'),
      ('~', null),
      ('~~~', null),
      (null, '"'),
      ('abc', 'abd'),
    ];
    for (final (lo, hi) in cases) {
      final k = orderBetween(lo, hi);
      expect(k, isNotNull, reason: '$lo..$hi');
      expect(between(k!, lo, hi), isTrue, reason: '$lo..$hi gave $k');
    }
  });

  test('orderBetween gives null when no key fits', () {
    // Nothing sorts between 'a' and 'a!' ('!' is the lowest character).
    expect(orderBetween('a', 'a!'), isNull);
  });

  test('repeated inserts keep a valid, strictly increasing order', () {
    final rnd = Random(1);
    final keys = <String>[];
    for (var i = 0; i < 300; i++) {
      final at = rnd.nextInt(keys.length + 1);
      final k = orderBetween(
        at > 0 ? keys[at - 1] : null,
        at < keys.length ? keys[at] : null,
      );
      if (k == null) continue; // the UI renumbers in this case
      keys.insert(at, k);
    }
    for (var i = 1; i < keys.length; i++) {
      expect(keys[i].compareTo(keys[i - 1]) > 0, isTrue);
      expect(isValidSpaceOrder(keys[i]), isTrue);
    }
  });

  test('spacedOrders is increasing and valid', () {
    final keys = spacedOrders(200);
    for (var i = 1; i < keys.length; i++) {
      expect(keys[i].compareTo(keys[i - 1]) > 0, isTrue);
    }
    expect(keys.every(isValidSpaceOrder), isTrue);
  });
}
