import 'dart:typed_data';

import 'package:dampchat/media/attachment_preview.dart';
import 'package:dampchat/media/attachment_sender.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  AttachmentSource file(String name, int size) =>
      AttachmentSource.bytes(name, Uint8List(size));

  Future<Future<ConfirmedAttachments?>> show(
    WidgetTester tester,
    List<AttachmentSource> files,
  ) async {
    late Future<ConfirmedAttachments?> result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = showAttachmentPreview(
              context,
              uploadLimit: () async => 1000,
              roomName: 'General',
              files: files,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('lists files with sizes, removes one, sends with caption', (
    tester,
  ) async {
    final result = await show(tester, [
      file('notes.txt', 2048),
      file('report.pdf', 10),
    ]);
    expect(find.text('Send 2 files to General'), findsOneWidget);
    expect(find.text('File · 2.0 KB'), findsOneWidget);
    expect(find.textContaining('Too big for this server'), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove report.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('report.pdf'), findsNothing);
    expect(find.text('Send to General'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '  for you  ');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    final confirmed = await result;
    expect(confirmed!.files.map((f) => f.name), ['notes.txt']);
    expect(confirmed.caption, 'for you');
  });

  testWidgets('cancel and removing every file return null', (tester) async {
    var result = await show(tester, [file('a.txt', 1)]);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await result, isNull);

    result = await show(tester, [file('a.txt', 1), file('b.txt', 1)]);
    await tester.tap(find.byTooltip('Remove a.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove b.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
    expect(await result, isNull);
  });
}
