import 'package:dampchat/desktop/background_pause.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late BuildContext inner;

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            PauseInBackground(
              child: Builder(
                builder: (context) {
                  inner = context;
                  return const SizedBox(height: 10);
                },
              ),
            ),
            Expanded(
              child: PauseWhileScrolling(
                child: ListView.builder(
                  itemCount: 200,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 50, child: Text('$i')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool ticking() => TickerMode.valuesOf(inner).enabled;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScrollPause.enabled.value = true;
  });
  tearDown(() => ScrollPause.enabled.value = false);

  testWidgets('loops hold still during a fling and resume after it settles', (
    tester,
  ) async {
    await pump(tester);
    expect(ticking(), isTrue);
    await tester.fling(find.text('3'), const Offset(0, -400), 1500);
    await tester.pump();
    expect(BackgroundPause.loopsPaused.value, isTrue);
    expect(ticking(), isFalse);
    // Ballistic scroll ends, then the settle delay passes.
    await tester.pumpAndSettle();
    await tester.pump(ScrollPause.settle + const Duration(milliseconds: 50));
    expect(BackgroundPause.loopsPaused.value, isFalse);
    expect(ticking(), isTrue);
  });

  testWidgets('wheel notches close together count as one scroll', (
    tester,
  ) async {
    await pump(tester);
    final at = tester.getCenter(find.text('2'));
    Future<void> notch() async {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: at, scrollDelta: const Offset(0, 60)),
      );
      await tester.pump();
    }

    await notch();
    expect(BackgroundPause.loopsPaused.value, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    await notch();
    await tester.pump(const Duration(milliseconds: 200));
    // 200 ms after the last notch: still within the settle delay.
    expect(BackgroundPause.loopsPaused.value, isTrue);
    await tester.pump(const Duration(milliseconds: 150));
    expect(BackgroundPause.loopsPaused.value, isFalse);
  });

  testWidgets('off: scrolling leaves loops running', (tester) async {
    await ScrollPause.setEnabled(false);
    await pump(tester);
    await tester.drag(find.text('3'), const Offset(0, -200));
    await tester.pump();
    expect(BackgroundPause.loopsPaused.value, isFalse);
  });

  testWidgets('a list removed mid-scroll releases the pause', (tester) async {
    await pump(tester);
    await tester.fling(find.text('3'), const Offset(0, -400), 1500);
    await tester.pump();
    expect(BackgroundPause.loopsPaused.value, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(BackgroundPause.loopsPaused.value, isFalse);
  });
}
