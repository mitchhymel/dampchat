import 'dart:typed_data';

import 'package:dampchat/media/attachment_sender.dart';
import 'package:dampchat/media/pending_attachments.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  AttachmentSource file(String name, int size) =>
      AttachmentSource.bytes(name, Uint8List(size));

  Future<void> show(
    WidgetTester tester,
    PendingAttachments pending, {
    VoidCallback? onAddMore,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: PendingAttachmentStrip(
              pending: pending,
              onAddMore: onAddMore,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows files, flags too big ones, removes with the X', (
    tester,
  ) async {
    final pending = PendingAttachments(uploadLimit: () async => 1000);
    addTearDown(pending.dispose);
    var added = 0;
    await show(tester, pending, onAddMore: () => added++);
    // Nothing pending: nothing shown.
    expect(find.byType(ListView), findsNothing);

    pending.add([file('notes.txt', 2048), file('report.pdf', 10)]);
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('10 B'), findsOneWidget);
    expect(find.textContaining('Too big'), findsOneWidget);
    expect(pending.tooBig(pending.items.first), isTrue);

    await tester.tap(find.byTooltip('Add more files'));
    expect(added, 1);

    await tester.tap(find.byTooltip('Remove notes.txt'));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsNothing);
    expect(pending.length, 1);

    final taken = pending.take();
    expect(taken.map((f) => f.name), ['report.pdf']);
    expect(pending.isEmpty, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('report.pdf'), findsNothing);
  });

  testWidgets('Remove all takes every file off, and Undo puts them back', (
    tester,
  ) async {
    final pending = PendingAttachments();
    addTearDown(pending.dispose);
    pending.add([file('a.txt', 3)]);
    await show(tester, pending);
    // Not offered for one file: its X does the same.
    expect(find.text('Remove all'), findsNothing);

    pending.add([file('b.txt', 3), file('c.txt', 3)]);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Remove all'));
    await tester.tap(find.text('Remove all'));
    await tester.pumpAndSettle();
    expect(pending.isEmpty, isTrue);
    expect(find.text('Removed 3 files'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(pending.items.map((i) => i.source.name), [
      'a.txt',
      'b.txt',
      'c.txt',
    ]);
  });
}
