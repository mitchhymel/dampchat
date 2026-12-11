import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dampchat/widgets/edge_swipe_back.dart';

void main() {
  Future<int Function()> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var backs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EdgeSwipeBack(
          onBack: () => backs++,
          behind: const SizedBox.expand(key: Key('behind')),
          child: Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < 50; i++) ListTile(title: Text('Row $i')),
              ],
            ),
          ),
        ),
      ),
    );
    return () => backs;
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset by) async {
    final g = await tester.startGesture(from, kind: PointerDeviceKind.touch);
    const steps = 10;
    for (var i = 0; i < steps; i++) {
      await g.moveBy(by / steps.toDouble());
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets('swipe in from the left edge goes back', (tester) async {
    final backs = await pump(tester);
    await drag(tester, const Offset(5, 400), const Offset(250, 0));
    expect(backs(), 1);
  });

  testWidgets('swipe in from the right edge goes back', (tester) async {
    final backs = await pump(tester);
    await drag(tester, const Offset(395, 400), const Offset(-250, 0));
    expect(backs(), 1);
  });

  testWidgets('a short swipe springs back', (tester) async {
    final backs = await pump(tester);
    final g = await tester.startGesture(const Offset(5, 400));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(5, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(backs(), 0);
    expect(find.byKey(const Key('behind')), findsNothing);
  });

  testWidgets('swipes away from the edge are ignored', (tester) async {
    final backs = await pump(tester);
    await drag(tester, const Offset(100, 400), const Offset(250, 0));
    expect(backs(), 0);
  });

  testWidgets('an outward swipe at the edge is ignored', (tester) async {
    final backs = await pump(tester);
    await drag(tester, const Offset(390, 400), const Offset(10, 0));
    expect(backs(), 0);
  });

  testWidgets('a vertical drag from the edge scrolls instead', (tester) async {
    final backs = await pump(tester);
    await drag(tester, const Offset(5, 600), const Offset(30, -300));
    expect(backs(), 0);
    expect(find.text('Row 0'), findsNothing);
  });

  testWidgets('a mouse drag never goes back', (tester) async {
    final backs = await pump(tester);
    final g = await tester.startGesture(
      const Offset(5, 400),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(250, 0));
    await g.up();
    await tester.pumpAndSettle();
    expect(backs(), 0);
  });
}
