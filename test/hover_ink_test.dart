import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/widgets/hover_ink.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: buildDampTheme(Brightness.dark),
      home: Scaffold(
        // A coloured box between the Scaffold's Material and the tap target
        // hid a plain InkWell's hover highlight.
        body: Container(color: const Color(0xFF123456), child: child),
      ),
    ),
  );

  testWidgets('shows the hand cursor and paints hover over a coloured box', (
    tester,
  ) async {
    var taps = 0;
    await pump(
      tester,
      Center(
        child: HoverInk(
          onTap: () => taps++,
          child: const SizedBox(width: 120, height: 40, child: Text('Space')),
        ),
      ),
    );

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.text('Space')));
    await tester.pumpAndSettle();

    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
    // The hover is drawn on HoverInk's own Material, above the coloured box.
    final ink = Material.of(tester.element(find.text('Space')));
    expect(ink, paints..rrect(color: DampColors.dark.hover));

    await tester.tap(find.text('Space'));
    expect(taps, 1);
  });

  testWidgets('no hand cursor when there is nothing to tap', (tester) async {
    await pump(
      tester,
      const Center(
        child: HoverInk(
          onTap: null,
          child: SizedBox(width: 120, height: 40, child: Text('Idle')),
        ),
      ),
    );
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.text('Idle')));
    await tester.pumpAndSettle();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      isNot(SystemMouseCursors.click),
    );
  });

  // Tests run as a desktop app (not web), where Material's own default is
  // the plain arrow.
  for (final (label, widget) in <(String, Widget)>[
    (
      'IconButton',
      IconButton(onPressed: () {}, icon: const Icon(Icons.search)),
    ),
    ('TextButton', TextButton(onPressed: () {}, child: const Text('Go'))),
    ('FilledButton', FilledButton(onPressed: () {}, child: const Text('Go'))),
    (
      'ListTile',
      Material(
        child: ListTile(onTap: () {}, title: const Text('Room')),
      ),
    ),
    (
      'PopupMenuButton icon',
      PopupMenuButton<int>(
        itemBuilder: (_) => const [PopupMenuItem(value: 1, child: Text('A'))],
      ),
    ),
    (
      'PopupMenuButton child',
      PopupMenuButton<int>(
        itemBuilder: (_) => const [PopupMenuItem(value: 1, child: Text('A'))],
        child: const ClickCursor(child: Text('Home')),
      ),
    ),
    (
      'InkWell with clickCursor',
      InkWell(mouseCursor: clickCursor, onTap: () {}, child: const Text('Row')),
    ),
  ]) {
    testWidgets('$label shows the hand cursor on desktop', (tester) async {
      await pump(tester, Center(child: SizedBox(width: 200, child: widget)));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.byWidget(widget)));
      await tester.pumpAndSettle();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
    });
  }
}
