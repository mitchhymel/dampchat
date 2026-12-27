import 'package:dampchat/widgets/tap_dismisses_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FocusNode a;
  late FocusNode b;
  var pressed = 0;

  setUp(() {
    a = FocusNode();
    b = FocusNode();
    pressed = 0;
  });
  tearDown(() {
    a.dispose();
    b.dispose();
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => TapDismissesKeyboard(child: child!),
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < 40; i++)
                      SizedBox(height: 40, child: Text('message $i')),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => pressed++,
                child: const Text('other'),
              ),
              TextButton(onPressed: a.requestFocus, child: const Text('reply')),
              TextFieldTapRegion(
                child: TextButton(
                  onPressed: () => pressed++,
                  child: const Text('send'),
                ),
              ),
              TextField(key: const ValueKey('a'), focusNode: a),
              TextField(key: const ValueKey('b'), focusNode: b),
            ],
          ),
        ),
      ),
    );
    await tester.showKeyboard(find.byKey(const ValueKey('a')));
    await tester.pump();
    expect(a.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  }

  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('a tap elsewhere puts the keyboard away', (tester) async {
    await show(tester);
    await tester.tap(find.text('message 2'));
    await tester.pump();
    expect(a.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  }, variant: ios);

  testWidgets('a button outside still gets the tap', (tester) async {
    await show(tester);
    await tester.tap(find.text('other'));
    await tester.pump();
    expect(pressed, 1);
    expect(a.hasFocus, isFalse);
  }, variant: ios);

  testWidgets('scrolling keeps the keyboard', (tester) async {
    await show(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(a.hasFocus, isTrue);
    // And the next tap still works.
    await tester.tap(find.byType(ListView));
    await tester.pump();
    expect(a.hasFocus, isFalse);
  }, variant: ios);

  testWidgets('buttons that are part of the field keep it', (tester) async {
    await show(tester);
    await tester.tap(find.text('send'));
    await tester.pump();
    expect(pressed, 1);
    expect(a.hasFocus, isTrue);
  }, variant: ios);

  testWidgets('a button that focuses the field keeps the keyboard up', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('reply'));
    await tester.pump();
    expect(a.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  }, variant: ios);

  testWidgets('tapping another field moves to it', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('b')));
    await tester.pump();
    expect(b.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  }, variant: ios);

  testWidgets('Android keeps the keyboard', (tester) async {
    await show(tester);
    await tester.tap(find.text('message 2'));
    await tester.pump();
    expect(a.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
