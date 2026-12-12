import 'dart:typed_data';

import 'package:dampchat/formatting/markdown_editing.dart';
import 'package:dampchat/media/attachment_sender.dart';
import 'package:dampchat/media/pending_attachments.dart';
import 'package:dampchat/messages/discard_draft.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:dampchat/widgets/message_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Discard draft in the + menu empties the composer, with Undo', (
    tester,
  ) async {
    final input = MarkdownEditingController();
    final pending = PendingAttachments();
    addTearDown(pending.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Builder(
              builder: (context) => MessageInput(
                controller: input,
                onSend: () {},
                hint: 'Message',
                attachments: pending,
                onAttach: (_) {},
                onDiscardDraft: () => discardDraft(
                  context,
                  input: input,
                  pending: pending,
                  replyTo: null,
                  setReply: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> openMenu() async {
      await tester.tap(find.byTooltip('Attach'));
      await tester.pumpAndSettle();
    }

    // Nothing written: nothing to discard.
    await openMenu();
    expect(find.text('Discard draft'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    input.text = 'half a thought';
    pending.add([AttachmentSource.bytes('a.txt', Uint8List(3))]);
    await tester.pumpAndSettle();
    await openMenu();
    await tester.tap(find.text('Discard draft'));
    await tester.pumpAndSettle();
    expect(input.text, isEmpty);
    expect(pending.isEmpty, isTrue);
    expect(find.text('Draft discarded'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(input.text, 'half a thought');
    expect(pending.items.single.source.name, 'a.txt');
  });
}
