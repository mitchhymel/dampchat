import 'dart:io';
import 'dart:ui' as ui;

import 'package:dampchat/notifications/taskbar_badge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const states = {
    'dot': TaskbarBadgeState(dot: true),
    'one': TaskbarBadgeState(count: 3, total: 3),
    'many': TaskbarBadgeState(count: 42, total: 42),
    'call': TaskbarBadgeState(callRoom: 'Room'),
    'call-unread': TaskbarBadgeState(callRoom: 'Room', count: 2),
  };

  test('descriptions', () {
    expect(states['dot']!.description, 'Unread messages');
    expect(states['one']!.description, '3 unread mentions or messages');
    expect(
      states['call-unread']!.description,
      'In a call in Room, 2 unread mentions or messages',
    );
    expect(const TaskbarBadgeState().isEmpty, isTrue);
  });

  testWidgets('draws every badge', (tester) async {
    final out = Platform.environment['BADGE_PNG_DIR'];
    for (final entry in states.entries) {
      for (final size in [16, 32]) {
        final image = await tester.runAsync(
          () => drawTaskbarBadge(entry.value, size),
        );
        expect(image!.width, size);
        final rgba = await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
        );
        // Something opaque in the middle.
        final mid = (size ~/ 2 * size + size ~/ 2) * 4;
        expect(rgba!.getUint8(mid + 3), greaterThan(0));
        if (out != null) {
          final png = await tester.runAsync(
            () => image.toByteData(format: ui.ImageByteFormat.png),
          );
          File('$out/${entry.key}-$size.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        }
      }
    }
  });
}
