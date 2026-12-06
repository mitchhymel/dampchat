import 'package:dampchat/emotes/shortcodes.dart';
import 'package:dampchat/formatting/markdown_editing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const packs = {
  'blobs': {'blobcat': 'mxc://x/cat', 'thumbsup': 'mxc://x/thumb'},
};

List<String> found(String text) => [
  for (final (m, _) in resolvedShortcodes(text, packs)) m[0]!,
];

void main() {
  test('unicode and custom shortcodes resolve', () {
    expect(found('hi :smile: and :blobcat: :nope: :blobs~blobcat:'), [
      ':smile:',
      ':blobcat:',
      ':blobs~blobcat:',
    ]);
  });

  test('custom emoji win over unicode ones with the same name', () {
    final (_, target) = resolvedShortcodes(':thumbsup:', packs).single;
    expect(target, isA<CustomShortcode>());
  });

  test('not inside code or unfinished', () {
    expect(found('`:smile:` and :smile'), isEmpty);
    expect(found('```\n:smile:\n```'), isEmpty);
  });

  test('unicode shortcodes become emoji when sent, custom ones stay', () {
    expect(
      replaceUnicodeShortcodes('ok :smile: :blobcat: `:smile:`', packs),
      'ok 😄 :blobcat: `:smile:`',
    );
    expect(replaceUnicodeShortcodes('no colons here', packs), 'no colons here');
  });

  testWidgets('composer colours resolved shortcodes', (tester) async {
    final controller = MarkdownEditingController(text: 'a :smile: :nope:')
      ..emojiColor = const Color(0xFF123456);
    late TextSpan span;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            span = controller.buildTextSpan(
              context: context,
              withComposing: false,
            );
            return const SizedBox();
          },
        ),
      ),
    );
    final colored = [
      for (final s in span.children!.cast<TextSpan>())
        if (s.style?.color == const Color(0xFF123456)) s.text,
    ];
    expect(colored, [':smile:']);
  });
}
