import 'dart:ui';

import 'package:dampchat/messages/message_gestures.dart';
import 'package:dampchat/messages/quick_reaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

Map<String, BasicEvent> data(Map<String, Map<String, Object?>> m) => {
  for (final e in m.entries) e.key: BasicEvent(type: e.key, content: e.value),
};

void main() {
  group('MessageGestures', () {
    test('defaults: double tap reacts 👍, swipe right replies', () {
      final g = MessageGestures.fromAccountData(const {});
      expect(g[MessageGesture.doubleTap].kind, GestureActionKind.react);
      expect(g[MessageGesture.doubleTap].key, '👍');
      expect(g[MessageGesture.tripleTap].isOff, isTrue);
      expect(g[MessageGesture.swipeRight].kind, GestureActionKind.reply);
      expect(g[MessageGesture.swipeLeft].isOff, isTrue);
    });

    test('keeps the older double-tap reaction setting', () {
      final g = MessageGestures.fromAccountData(
        data({
          quickReactionType: {
            'key': 'mxc://x/party',
            'shortcode': 'party',
            'enabled': true,
          },
        }),
      );
      final d = g[MessageGesture.doubleTap];
      expect(d.kind, GestureActionKind.react);
      expect(d.key, 'mxc://x/party');
      expect(d.emojiLabel, ':party:');

      final off = MessageGestures.fromAccountData(
        data({
          quickReactionType: {'key': '❤️', 'enabled': false},
        }),
      );
      expect(off[MessageGesture.doubleTap].isOff, isTrue);
      expect(off[MessageGesture.doubleTap].key, '❤️');
    });

    test('new setting wins over the old one and round-trips', () {
      final g = MessageGestures.defaults
          .withAction(
            MessageGesture.doubleTap,
            const GestureAction(GestureActionKind.reply, key: '🔥'),
          )
          .withAction(
            MessageGesture.swipeLeft,
            const GestureAction(GestureActionKind.react, key: '😂'),
          );
      final back = MessageGestures.fromAccountData(
        data({
          messageGesturesType: g.toJson(),
          quickReactionType: {'key': '👍', 'enabled': true},
        }),
      );
      for (final x in MessageGesture.values) {
        expect(back[x], g[x], reason: x.name);
      }
      // The menu's first emoji is the first gesture that reacts.
      expect(back.favouriteReaction.key, '😂');
    });

    test('unknown actions are treated as off', () {
      final g = MessageGestures.fromAccountData(
        data({
          messageGesturesType: {
            'triple_tap': {'action': 'teleport'},
          },
        }),
      );
      expect(g[MessageGesture.tripleTap].isOff, isTrue);
    });
  });

  group('TapCounter', () {
    Duration ms(int v) => Duration(milliseconds: v);

    test('counts double and triple taps', () {
      final t = TapCounter();
      const p = Offset(10, 10);
      t.down(p, ms(0));
      expect(t.up(p, ms(50)), 1);
      t.down(p, ms(150));
      expect(t.up(p, ms(200)), 2);
      t.down(p, ms(300));
      expect(t.up(p, ms(350)), 3);
    });

    test('slow taps, far taps and drags start over', () {
      final t = TapCounter();
      const p = Offset(10, 10);
      t.down(p, ms(0));
      t.up(p, ms(50));
      t.down(p, ms(600));
      expect(t.up(p, ms(650)), 1, reason: 'too slow');
      t.down(const Offset(200, 10), ms(700));
      expect(t.up(const Offset(200, 10), ms(750)), 1, reason: 'too far');
      t.down(p, ms(800));
      expect(t.up(const Offset(100, 10), ms(850)), 0, reason: 'a drag');
      t.down(p, ms(900));
      expect(t.up(p, ms(950)), 1);
    });
  });
}
