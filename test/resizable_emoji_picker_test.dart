import 'package:dampchat/messages/emoji_picker.dart';
import 'package:dampchat/settings/emoji_picker_prefs.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/widgets/resizable_dialog.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return ctx;
  }

  Size dialogSize(WidgetTester tester) => tester.getSize(find.byType(Dialog));

  testWidgets('dragging the corner resizes the picker, remembers the size '
      'and with "Show more emoji" fits more per row at the same size', (
    tester,
  ) async {
    await EmojiPickerPrefs.setResizeGrowsEmoji(false);
    final ctx = await pumpHost(tester);
    showEmojiPicker(ctx, client: _FakeClient());
    await tester.pumpAndSettle();

    expect(dialogSize(tester), EmojiPickerPrefs.defaultDialogSize);
    final cell = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_EmojiCell',
    );
    final cellBefore = tester.getSize(cell.first).width;

    // Bottom-right corner: dragging it 50 right and 40 down grows the
    // centred dialog by twice that.
    final corner = find.byKey(const ValueKey('resize-grip-1.0-1.0'));
    await tester.drag(
      corner,
      const Offset(50, 40),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(dialogSize(tester), const Size(500, 540));
    expect(await EmojiPickerPrefs.dialogSize(), const Size(500, 540));
    expect(find.byType(ResizableDialog), findsOneWidget);
    expect(
      tester.getSize(cell.first).width,
      moreOrLessEquals(cellBefore, epsilon: 2),
    );

    // Never smaller than the minimum.
    final left = find.byKey(const ValueKey('resize-grip--1.0-0.0'));
    await tester.drag(
      left,
      const Offset(400, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(dialogSize(tester).width, EmojiPickerPrefs.minDialogSize.width);

    // Close and reopen: the saved size is used.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    showEmojiPicker(ctx, client: _FakeClient());
    await tester.pumpAndSettle();
    expect(dialogSize(tester), Size(EmojiPickerPrefs.minDialogSize.width, 540));
  });

  testWidgets('by default ("Bigger emoji") the emoji grow with the picker', (
    tester,
  ) async {
    await EmojiPickerPrefs.setResizeGrowsEmoji(true);
    await EmojiPickerPrefs.setDialogSize(EmojiPickerPrefs.defaultDialogSize);
    final ctx = await pumpHost(tester);
    showEmojiPicker(ctx, client: _FakeClient());
    await tester.pumpAndSettle();
    final cell = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_EmojiCell',
    );
    final before = tester.getSize(cell.first).width;
    await tester.drag(
      find.byKey(const ValueKey('resize-grip-1.0-0.0')),
      const Offset(100, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    // 400 -> 600 wide: same emoji per row, so each cell is ~1.5x wider.
    expect(
      tester.getSize(cell.first).width,
      moreOrLessEquals(before * 584 / 384, epsilon: 1),
    );
  });
}

class _FakeClient extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};
}
