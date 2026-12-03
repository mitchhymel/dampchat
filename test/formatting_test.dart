import 'package:dampchat/formatting/markdown_editing.dart';
import 'package:dampchat/formatting/markdown_to_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

TextEditingValue v(String text, int start, [int? end]) => TextEditingValue(
  text: text,
  selection: TextSelection(baseOffset: start, extentOffset: end ?? start),
);

void main() {
  group('markdownToMatrixHtml', () {
    test('inline formats', () {
      expect(
        markdownToMatrixHtml('**b** *i* __u__ ~~s~~ `c` ||sp||'),
        '<strong>b</strong> <em>i</em> <u>u</u> <del>s</del> '
        '<code>c</code> <span data-mx-spoiler="">sp</span>',
      );
    });
    test('snake_case stays plain', () {
      expect(markdownToMatrixHtml('snake_case_name'), 'snake_case_name');
    });
    test('bare links become anchors', () {
      expect(
        markdownToMatrixHtml('go to https://example.com/a_b now'),
        'go to <a href="https://example.com/a_b">https://example.com/a_b</a> now',
      );
    });
    test('raw html is escaped', () {
      expect(markdownToMatrixHtml('<b>x</b>'), '&lt;b&gt;x&lt;/b&gt;');
    });
    test('line breaks', () {
      expect(markdownToMatrixHtml('a\nb'), 'a<br/>b');
    });
  });

  group('applyFormat', () {
    test('wraps selection', () {
      final r = applyFormat(v('hello world', 6, 11), MdFormat.bold);
      expect(r.text, 'hello **world**');
      expect(r.selection, const TextSelection(baseOffset: 8, extentOffset: 13));
    });
    test('unwraps when already wrapped', () {
      final r = applyFormat(v('hello **world**', 8, 13), MdFormat.bold);
      expect(r.text, 'hello world');
    });
    test('italic does not unwrap bold', () {
      final r = applyFormat(v('**world**', 2, 7), MdFormat.italic);
      expect(r.text, '***world***');
    });
    test('collapsed inserts markers around cursor', () {
      final r = applyFormat(v('hi ', 3), MdFormat.strike);
      expect(r.text, 'hi ~~~~');
      expect(r.selection.baseOffset, 5);
    });
    test('keeps spaces outside', () {
      final r = applyFormat(v('a word b', 1, 7), MdFormat.italic);
      expect(r.text, 'a *word* b');
    });
    test('numbered list', () {
      final r = applyFormat(v('one\ntwo', 0, 7), MdFormat.numbers);
      expect(r.text, '1. one\n2. two');
      final back = applyFormat(r, MdFormat.numbers);
      expect(back.text, 'one\ntwo');
    });
    test('quote current line', () {
      final r = applyFormat(v('a\nquote me', 4), MdFormat.quote);
      expect(r.text, 'a\n> quote me');
      expect(r.selection.baseOffset, 6);
    });
    test('code block', () {
      final r = applyFormat(v('x code', 2, 6), MdFormat.codeBlock);
      expect(r.text, 'x \n```\ncode\n```');
    });
  });

  test('preview flags', () {
    final f = markdownFlags('**b** `c` see https://a.com/x_y_z');
    expect(f[2] & MdFlag.bold, MdFlag.bold);
    expect(f[0] & MdFlag.marker, MdFlag.marker);
    expect(f[7] & MdFlag.code, MdFlag.code);
    expect(f[30] & MdFlag.italic, 0);
    expect(f[30] & MdFlag.link, MdFlag.link);
  });
}
