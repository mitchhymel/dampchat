import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../emotes/shortcodes.dart';
import 'formatted_body.dart' show monoFamily, monoFallback;
import 'links.dart';

/// Composer controller that previews Markdown as you type: **bold** shows
/// bold, `code` shows monospace and so on, with the markers dimmed. The text
/// itself stays plain Markdown, which is what gets sent.
class MarkdownEditingController extends TextEditingController {
  /// Set by the composer so the preview follows the theme.
  Color mutedColor = const Color(0xFF94A0AA);
  Color linkColor = const Color(0xFF4EA8F0);
  Color codeBackground = const Color(0x33000000);

  /// Colour of `:shortcode:`s that become an emoji when sent.
  Color emojiColor = const Color(0xFFE8A93B);

  /// The custom emoji the composer's room offers (pack slug -> shortcode
  /// -> mxc), so `:name:` of one of them is highlighted. Set by the
  /// composer.
  Map<String, Map<String, String>> emotePacks = const {};

  MarkdownEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = this.text;
    if (text.isEmpty) return TextSpan(style: style, text: text);
    final flags = markdownFlags(text);
    for (final (m, _) in resolvedShortcodes(text, emotePacks, flags: flags)) {
      for (var i = m.start; i < m.end; i++) {
        flags[i] |= MdFlag.emoji;
      }
    }
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    for (var i = composing.start; i < composing.end && i >= 0; i++) {
      flags[i] |= MdFlag.composing;
    }
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || flags[i] != flags[start]) {
        spans.add(
          TextSpan(text: text.substring(start, i), style: _style(flags[start])),
        );
        start = i;
      }
    }
    return TextSpan(style: style, children: spans);
  }

  TextStyle? _style(int f) {
    if (f == 0) return null;
    final decorations = [
      if (f & (MdFlag.underline | MdFlag.composing | MdFlag.link) != 0)
        TextDecoration.underline,
      if (f & MdFlag.strike != 0) TextDecoration.lineThrough,
    ];
    final marker = f & MdFlag.marker != 0;
    final code = f & MdFlag.code != 0;
    return TextStyle(
      fontWeight: f & MdFlag.bold != 0 ? FontWeight.w700 : null,
      fontStyle: f & MdFlag.italic != 0 ? FontStyle.italic : null,
      decoration: decorations.isEmpty
          ? null
          : TextDecoration.combine(decorations),
      color: f & MdFlag.emoji != 0
          ? emojiColor
          : marker
          ? mutedColor
          : f & MdFlag.link != 0
          ? linkColor
          : f & MdFlag.quote != 0
          ? mutedColor
          : null,
      backgroundColor: code || f & MdFlag.spoiler != 0 ? codeBackground : null,
      fontFamily: code ? monoFamily : null,
      fontFamilyFallback: code ? monoFallback : null,
    );
  }
}

/// Bit flags for [markdownFlags].
abstract final class MdFlag {
  static const bold = 1;
  static const italic = 2;
  static const underline = 4;
  static const strike = 8;
  static const code = 16;
  static const spoiler = 32;
  static const link = 64;
  static const quote = 128;
  static const marker = 256;
  static const composing = 512;

  /// A `:shortcode:` that becomes an emoji when sent.
  static const emoji = 1024;
}

class _Rule {
  final RegExp pattern;
  final int flag;

  /// Length of the opening and closing markers, dimmed in the preview.
  final int marker;

  _Rule(String pattern, this.flag, this.marker)
    : pattern = RegExp(pattern, multiLine: true, dotAll: false);
}

final _codeBlock = RegExp(r'```[\s\S]*?(```|$)');
final _inlineCode = RegExp(r'`[^`\n]+`');
final _rules = [
  _Rule(r'\*\*(?=\S)(.+?)(?<=\S)\*\*', MdFlag.bold, 2),
  _Rule(r'(?<![_\w])__(?=\S)(.+?)(?<=\S)__(?![_\w])', MdFlag.underline, 2),
  _Rule(r'(?<![*\w])\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?![*\w])', MdFlag.italic, 1),
  _Rule(r'(?<![_\w])_(?=[^\s_])(.+?)(?<=[^\s_])_(?![_\w])', MdFlag.italic, 1),
  _Rule(r'~~(?=\S)(.+?)(?<=\S)~~', MdFlag.strike, 2),
  _Rule(r'\|\|(.+?)\|\|', MdFlag.spoiler, 2),
];
final _quote = RegExp(r'^>.*$', multiLine: true);
final _listMarker = RegExp(r'^\s*(?:[-*+]|\d+[.)])\s', multiLine: true);
final _heading = RegExp(r'^(#{1,6}) .*$', multiLine: true);
final _mdLink = RegExp(r'\[([^\]\n]+)\]\(([^)\s]+)\)');

/// Per-character [MdFlag]s for the Markdown in [text]. Approximates what
/// the sender's Markdown parser will do, for a live preview.
List<int> markdownFlags(String text) {
  final flags = List<int>.filled(text.length, 0);
  void mark(int start, int end, int flag) {
    for (var i = start; i < end; i++) {
      flags[i] |= flag;
    }
  }

  bool inCode(int start, int end) {
    for (var i = start; i < end; i++) {
      if (flags[i] & MdFlag.code != 0) return true;
    }
    return false;
  }

  for (final m in _codeBlock.allMatches(text)) {
    mark(m.start, m.end, MdFlag.code);
    mark(m.start, m.start + 3, MdFlag.marker);
    if (m[1]!.isNotEmpty) mark(m.end - 3, m.end, MdFlag.marker);
  }
  for (final m in _inlineCode.allMatches(text)) {
    if (inCode(m.start, m.end)) continue;
    mark(m.start, m.end, MdFlag.code);
    mark(m.start, m.start + 1, MdFlag.marker);
    mark(m.end - 1, m.end, MdFlag.marker);
  }
  for (final m in _quote.allMatches(text)) {
    if (inCode(m.start, m.end)) continue;
    mark(m.start, m.end, MdFlag.quote);
    mark(m.start, m.start + 1, MdFlag.marker);
  }
  for (final m in _heading.allMatches(text)) {
    if (inCode(m.start, m.end)) continue;
    mark(m.start, m.end, MdFlag.bold);
    mark(m.start, m.start + m[1]!.length, MdFlag.marker);
  }
  for (final m in _listMarker.allMatches(text)) {
    if (inCode(m.start, m.end)) continue;
    mark(m.start, m.end, MdFlag.marker);
  }
  for (final m in _mdLink.allMatches(text)) {
    if (inCode(m.start, m.end)) continue;
    final textEnd = m.start + 1 + m[1]!.length;
    mark(m.start + 1, textEnd, MdFlag.link);
    mark(m.start, m.start + 1, MdFlag.marker);
    mark(textEnd, m.end, MdFlag.marker);
  }
  for (final m in bareUrlPattern.allMatches(text)) {
    if (inCode(m.start, m.end)) continue;
    if (flags[m.start] & MdFlag.marker != 0) continue; // Inside [](url).
    mark(m.start, m.end, MdFlag.link);
  }
  for (final rule in _rules) {
    for (final m in rule.pattern.allMatches(text)) {
      if (inCode(m.start, m.end)) continue;
      // Don't treat a URL's underscores as italics.
      if (flags[m.start] & MdFlag.link != 0) continue;
      mark(m.start, m.end, rule.flag);
      mark(m.start, m.start + rule.marker, MdFlag.marker);
      mark(m.end - rule.marker, m.end, MdFlag.marker);
    }
  }
  return flags;
}

/// The formatting actions the composer's toolbar and shortcuts offer.
enum MdFormat {
  bold('**', 'Bold', Icons.format_bold, LogicalKeyboardKey.keyB),
  italic('*', 'Italic', Icons.format_italic, LogicalKeyboardKey.keyI),
  underline(
    '__',
    'Underline',
    Icons.format_underlined,
    LogicalKeyboardKey.keyU,
  ),
  strike(
    '~~',
    'Strikethrough',
    Icons.format_strikethrough,
    LogicalKeyboardKey.keyX,
    true,
  ),
  code('`', 'Code', Icons.code, LogicalKeyboardKey.keyE),
  spoiler(
    '||',
    'Spoiler',
    Icons.visibility_off_outlined,
    LogicalKeyboardKey.keyS,
    true,
  ),
  link('', 'Link', Icons.link, LogicalKeyboardKey.keyK),
  // Block formats are toolbar-only: their natural shortcuts clash with
  // browser keys or depend on the keyboard layout.
  quote('> ', 'Quote', Icons.format_quote),
  codeBlock('```', 'Code block', Icons.data_object),
  bullets('- ', 'Bulleted list', Icons.format_list_bulleted),
  numbers('1. ', 'Numbered list', Icons.format_list_numbered);

  final String marker;
  final String label;
  final IconData icon;
  final LogicalKeyboardKey? key;
  final bool shift;

  const MdFormat(
    this.marker,
    this.label,
    this.icon, [
    this.key,
    this.shift = false,
  ]);

  bool get isLinePrefix => this == quote || this == bullets || this == numbers;

  /// "Ctrl+Shift+X" or "⌘⇧X", for tooltips.
  String? shortcutLabel(bool apple) {
    final k = key?.keyLabel.toUpperCase();
    if (k == null) return null;
    final keys = apple
        ? '⌘${shift ? '⇧' : ''}$k'
        : 'Ctrl+${shift ? 'Shift+' : ''}$k';
    // Without a selection, Ctrl/⌘+K opens the quick switcher.
    return this == link ? '$keys with text selected' : keys;
  }
}

/// Applies [format] to the selection in [value]. Inline formats wrap the
/// selection (or unwrap it if it's already wrapped); line formats prefix
/// each selected line (or remove the prefix).
TextEditingValue applyFormat(TextEditingValue value, MdFormat format) {
  var sel = value.selection;
  if (!sel.isValid) {
    sel = TextSelection.collapsed(offset: value.text.length);
  }
  if (format.isLinePrefix) return _toggleLinePrefix(value, sel, format);
  if (format == MdFormat.codeBlock) return _codeBlockFormat(value, sel);
  return _toggleWrap(value, sel, format.marker);
}

TextEditingValue _toggleWrap(
  TextEditingValue value,
  TextSelection sel,
  String marker,
) {
  final text = value.text;
  final start = sel.start;
  final end = sel.end;
  final n = marker.length;
  final selected = text.substring(start, end);

  // Already wrapped outside the selection: **|text|** -> unwrap.
  if (start >= n &&
      end + n <= text.length &&
      text.substring(start - n, start) == marker &&
      text.substring(end, end + n) == marker &&
      !(marker == '*' && _isDoubled(text, start - n, end, '*')) &&
      !(marker == '_' && _isDoubled(text, start - n, end, '_'))) {
    return TextEditingValue(
      text: text
          .replaceRange(end, end + n, '')
          .replaceRange(start - n, start, ''),
      selection: TextSelection(baseOffset: start - n, extentOffset: end - n),
    );
  }
  // Selection includes the markers: |**text**| -> unwrap.
  if (selected.length >= 2 * n &&
      selected.startsWith(marker) &&
      selected.endsWith(marker)) {
    final inner = selected.substring(n, selected.length - n);
    return TextEditingValue(
      text: text.replaceRange(start, end, inner),
      selection: TextSelection(
        baseOffset: start,
        extentOffset: start + inner.length,
      ),
    );
  }
  // Keep surrounding spaces outside the markers: "**word** " not "**word **".
  final lead = selected.length - selected.trimLeft().length;
  final trail = selected.length - selected.trimRight().length;
  final s = start + lead;
  final e = selected.trim().isEmpty ? s : end - trail;
  final inner = text.substring(s, e);
  return TextEditingValue(
    text: text.replaceRange(s, e, '$marker$inner$marker'),
    selection: TextSelection(
      baseOffset: s + n,
      extentOffset: s + n + inner.length,
    ),
  );
}

/// Whether single-char markers at [start] and [end] are really part of a
/// doubled marker (so `*` shouldn't unwrap `**bold**`).
bool _isDoubled(String text, int start, int end, String c) =>
    (start > 0 && text[start - 1] == c) ||
    (end + 1 < text.length && text[end + 1] == c);

TextEditingValue _toggleLinePrefix(
  TextEditingValue value,
  TextSelection sel,
  MdFormat format,
) {
  final text = value.text;
  final lineStart = sel.start == 0
      ? 0
      : text.lastIndexOf('\n', sel.start - 1) + 1;
  var lineEnd = text.indexOf('\n', sel.end);
  if (lineEnd == -1) lineEnd = text.length;
  final lines = text.substring(lineStart, lineEnd).split('\n');

  final pattern = switch (format) {
    MdFormat.quote => RegExp(r'^> ?'),
    MdFormat.bullets => RegExp(r'^[-*+] '),
    _ => RegExp(r'^\d+[.)] '),
  };
  final remove = lines.every((l) => pattern.hasMatch(l));
  var i = 0;
  final changed = lines
      .map((l) {
        if (remove) return l.replaceFirst(pattern, '');
        i++;
        final prefix = format == MdFormat.numbers ? '$i. ' : format.marker;
        return '$prefix$l';
      })
      .join('\n');

  final newText = text.replaceRange(lineStart, lineEnd, changed);
  final delta = changed.length - (lineEnd - lineStart);
  final collapsed = sel.isCollapsed;
  final firstDelta = remove
      ? -(pattern.firstMatch(lines.first)?.group(0)?.length ?? 0)
      : (format == MdFormat.numbers ? 3 : format.marker.length);
  final base = (sel.start + firstDelta).clamp(lineStart, newText.length);
  return TextEditingValue(
    text: newText,
    selection: collapsed
        ? TextSelection.collapsed(offset: base)
        : TextSelection(
            baseOffset: lineStart,
            extentOffset: (lineEnd + delta).clamp(0, newText.length),
          ),
  );
}

TextEditingValue _codeBlockFormat(TextEditingValue value, TextSelection sel) {
  final text = value.text;
  final selected = text.substring(sel.start, sel.end);
  final before = sel.start == 0 || text[sel.start - 1] == '\n' ? '' : '\n';
  final after = sel.end == text.length || text[sel.end] == '\n' ? '' : '\n';
  final block = '$before```\n$selected\n```$after';
  final cursor = sel.start + before.length + 4;
  return TextEditingValue(
    text: text.replaceRange(sel.start, sel.end, block),
    selection: TextSelection(
      baseOffset: cursor,
      extentOffset: cursor + selected.length,
    ),
  );
}

/// Replaces the selection with a Markdown link `[label](url)`.
TextEditingValue insertLink(TextEditingValue value, String label, String url) {
  var sel = value.selection;
  if (!sel.isValid) sel = TextSelection.collapsed(offset: value.text.length);
  final shown = label.trim().isEmpty ? url : label.trim();
  final md = '[$shown]($url)';
  return TextEditingValue(
    text: value.text.replaceRange(sel.start, sel.end, md),
    selection: TextSelection.collapsed(offset: sel.start + md.length),
  );
}
