import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dampchat/widgets/motion.dart';

void main() {
  Widget app(Widget child, {bool reduced = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  );

  double opacityOf(WidgetTester tester, Finder child) => tester
      .widget<Opacity>(find.ancestor(of: child, matching: find.byType(Opacity)))
      .opacity;

  testWidgets('FadeSlideIn fades in once', (tester) async {
    const child = Text('hi');
    await tester.pumpWidget(app(const FadeSlideIn(child: child)));
    expect(opacityOf(tester, find.text('hi')), 0);
    await tester.pumpAndSettle();
    expect(opacityOf(tester, find.text('hi')), 1);
  });

  testWidgets('FadeSlideIn shows at once with reduced motion', (tester) async {
    await tester.pumpWidget(
      app(const FadeSlideIn(child: Text('hi')), reduced: true),
    );
    expect(opacityOf(tester, find.text('hi')), 1);
  });

  testWidgets('FadeOnChange replays when its trigger changes and keeps state', (
    tester,
  ) async {
    Widget build(Object trigger) => app(
      FadeOnChange(
        trigger: trigger,
        child: TextField(key: const Key('f'), controller: _c),
      ),
    );
    await tester.pumpWidget(build('a'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('f')), 'kept');
    await tester.pumpWidget(build('b'));
    expect(opacityOf(tester, find.byKey(const Key('f'))), 0);
    await tester.pumpAndSettle();
    expect(opacityOf(tester, find.byKey(const Key('f'))), 1);
    expect(_c.text, 'kept');
  });

  testWidgets('DelayedSpinner waits before showing', (tester) async {
    await tester.pumpWidget(app(const DelayedSpinner()));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('Motion.of is zero when reduced', (tester) async {
    late Duration on, off;
    await tester.pumpWidget(
      app(Builder(builder: (c) => Text('${on = Motion.of(c, Motion.quick)}'))),
    );
    await tester.pumpWidget(
      app(
        Builder(builder: (c) => Text('${off = Motion.of(c, Motion.quick)}')),
        reduced: true,
      ),
    );
    expect(on, Motion.quick);
    expect(off, Duration.zero);
  });
}

final _c = TextEditingController();
