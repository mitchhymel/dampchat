import 'package:dampchat/shortcuts/shortcut_bindings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bindings = ShortcutBindings.instance;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await bindings.resetAll();
  });

  KeyCombo ctrl(LogicalKeyboardKey k, {bool shift = false}) =>
      KeyCombo(k, primary: true, shift: shift);

  test('defaults have no clashes', () {
    for (final a in ShortcutAction.values) {
      for (final c in a.defaults) {
        expect(bindings.conflictFor(a, c), isNull, reason: '${a.name} $c');
        expect(whyNotAllowed(c), isNull, reason: '${a.name} $c');
      }
    }
  });

  test('Ctrl+F is both room search and settings search', () {
    final f = ctrl(LogicalKeyboardKey.keyF);
    expect(bindings.conflictFor(ShortcutAction.settingsSearch, f), isNull);
    expect(
      bindings.conflictFor(ShortcutAction.searchAll, f),
      ShortcutAction.searchRoom,
    );
  });

  test('assigning takes the keys from the clashing shortcut', () async {
    final b = ctrl(LogicalKeyboardKey.keyB);
    await bindings.assign(ShortcutAction.inbox, [b]);
    expect(bindings.of(ShortcutAction.inbox), [b]);
    expect(bindings.of(ShortcutAction.bold), isEmpty);
    expect(bindings.isCustom(ShortcutAction.bold), isTrue);
    await bindings.reset(ShortcutAction.bold);
    expect(bindings.of(ShortcutAction.inbox), isEmpty);
    expect(bindings.isCustom(ShortcutAction.bold), isFalse);
  });

  test('saving the defaults is not custom', () async {
    await bindings.assign(ShortcutAction.bold, ShortcutAction.bold.defaults);
    expect(bindings.anyCustom, isFalse);
  });

  test('round trips through JSON', () async {
    await bindings.assign(ShortcutAction.quickSwitcher, [
      ctrl(LogicalKeyboardKey.keyP),
      const KeyCombo(LogicalKeyboardKey.f2, alt: true),
    ]);
    await bindings.assign(ShortcutAction.help, []);
    final json = bindings.toJson();
    await bindings.resetAll();
    bindings.restore(json);
    expect(bindings.of(ShortcutAction.quickSwitcher), [
      ctrl(LogicalKeyboardKey.keyP),
      const KeyCombo(LogicalKeyboardKey.f2, alt: true),
    ]);
    expect(bindings.of(ShortcutAction.help), isEmpty);
  });

  test('plain typing keys and reserved keys are refused', () {
    expect(whyNotAllowed(const KeyCombo(LogicalKeyboardKey.keyA)), isNotNull);
    expect(
      whyNotAllowed(const KeyCombo(LogicalKeyboardKey.keyA, shift: true)),
      isNotNull,
    );
    expect(whyNotAllowed(ctrl(LogicalKeyboardKey.keyC)), contains('Copy'));
    expect(
      whyNotAllowed(const KeyCombo(LogicalKeyboardKey.enter)),
      contains('Send'),
    );
    expect(whyNotAllowed(const KeyCombo(LogicalKeyboardKey.f5)), isNull);
    expect(
      whyNotAllowed(const KeyCombo(LogicalKeyboardKey.keyA, alt: true)),
      isNull,
    );
  });

  test('number pad and layout variants count as the same key', () {
    expect(
      ctrl(LogicalKeyboardKey.numpadAdd).sameAs(ctrl(LogicalKeyboardKey.equal)),
      isTrue,
    );
    expect(
      ctrl(LogicalKeyboardKey.numpad0).sameAs(ctrl(LogicalKeyboardKey.digit0)),
      isTrue,
    );
  });

  testWidgets('matches the keys pressed', (tester) async {
    await bindings.assign(ShortcutAction.inbox, [
      const KeyCombo(LogicalKeyboardKey.f4, alt: true),
    ]);
    final hits = <KeyEvent>[];
    HardwareKeyboard.instance.addHandler((e) {
      if (bindings.matches(ShortcutAction.inbox, e)) hits.add(e);
      return false;
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    expect(hits, isEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(hits, hasLength(1));
  });
}
