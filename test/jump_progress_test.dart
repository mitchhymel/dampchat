import 'package:dampchat/messages/jump_progress.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, bool visible, VoidCallback onCancel) =>
      tester.pumpWidget(
        MaterialApp(
          theme: buildDampTheme(Brightness.dark),
          home: Scaffold(
            body: Center(
              child: JumpProgressPill(visible: visible, onCancel: onCancel),
            ),
          ),
        ),
      );

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.text('Loading message…'),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  testWidgets('stays hidden for quick jumps, then shows', (tester) async {
    await pump(tester, true, () {});
    expect(opacity(tester), 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(tester), 0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 1);

    // Done: hides again.
    await pump(tester, false, () {});
    expect(opacity(tester), 0);
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('a jump that ends before the delay never shows it', (
    tester,
  ) async {
    await pump(tester, true, () {});
    await tester.pump(const Duration(milliseconds: 100));
    await pump(tester, false, () {});
    await tester.pump(const Duration(milliseconds: 400));
    expect(opacity(tester), 0);
  });

  testWidgets('cancel button calls onCancel', (tester) async {
    var cancelled = 0;
    await pump(tester, true, () => cancelled++);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byTooltip('Cancel'));
    expect(cancelled, 1);
  });
}
