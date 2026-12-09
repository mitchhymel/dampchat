import 'package:dampchat/messages/emoji_picker.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/widgets/composer_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

void main() {
  testWidgets('popover sits above the composer, right-aligned, and closes '
      'with the pick', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final link = LayerLink();
    final anchor = GlobalKey();
    final client = _FakeClient();
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              ctx = context;
              return Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 0, 40, 16),
                  child: CompositedTransformTarget(
                    link: link,
                    child: SizedBox(key: anchor, width: 700, height: 48),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    ComposerPick? result;
    var done = false;
    showComposerPicker(
      ctx,
      link: link,
      anchorKey: anchor,
      client: client,
      packs: const [],
      gifs: false,
    ).then((r) {
      result = r;
      done = true;
    });
    await tester.pumpAndSettle();

    final popover = tester.getRect(find.byType(ComposerPickerPopover));
    final composer = tester.getRect(find.byKey(anchor));
    expect(popover.right, moreOrLessEquals(composer.right));
    expect(popover.bottom, moreOrLessEquals(composer.top - 8));
    expect(popover.top, greaterThanOrEqualTo(0));
    expect(find.text('Emoji'), findsOneWidget);
    expect(find.text('GIFs'), findsNothing);

    // Picking an emoji closes the popover with it.
    await tester.enterText(find.byType(TextField), 'grinning');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(result, isA<EmojiPick>());
    expect((result! as EmojiPick).item, isA<PickerItem>());
    expect(find.byType(ComposerPickerPopover), findsNothing);
  });

  testWidgets('tapping outside closes with null', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final link = LayerLink();
    final anchor = GlobalKey();
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              ctx = context;
              return Align(
                alignment: Alignment.bottomCenter,
                child: CompositedTransformTarget(
                  link: link,
                  child: SizedBox(key: anchor, width: 700, height: 48),
                ),
              );
            },
          ),
        ),
      ),
    );
    var done = false;
    ComposerPick? result = const EmojiPick(PickerItem(key: 'x', label: 'x'));
    showComposerPicker(
      ctx,
      link: link,
      anchorKey: anchor,
      client: _FakeClient(),
      packs: const [],
      gifs: false,
    ).then((r) {
      result = r;
      done = true;
    });
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(result, isNull);
  });
}

class _FakeClient extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};
}
