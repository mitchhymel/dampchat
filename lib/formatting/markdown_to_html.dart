// Adapted from the matrix Dart SDK's lib/src/utils/markdown.dart
// (SPDX-FileCopyrightText: 2019-Present Famedly GmbH,
// SPDX-License-Identifier: AGPL-3.0-or-later). The SDK doesn't export it,
// and dampchat adds Discord-style __underline__ on top.

import 'dart:convert';

import 'package:markdown/markdown.dart';

const _attr = HtmlEscape(HtmlEscapeMode.attribute);

/// `__text__` renders as underline, like Discord, rather than as bold.
class UnderlineSyntax extends DelimiterSyntax {
  UnderlineSyntax()
    : super(
        '_+',
        requiresDelimiterRun: true,
        allowIntraWord: false,
        tags: [DelimiterTag('em', 1), DelimiterTag('u', 2)],
      );
}

/// `||text||` becomes a spoiler (MSC2010 / spec `data-mx-spoiler`).
class SpoilerSyntax extends DelimiterSyntax {
  SpoilerSyntax()
    : super(
        r'\|\|',
        requiresDelimiterRun: true,
        tags: [DelimiterTag('span', 2)],
      );

  @override
  Iterable<Node>? close(
    InlineParser parser,
    Delimiter opener,
    Delimiter closer, {
    required String tag,
    required List<Node> Function() getChildren,
  }) {
    final element = Element('span', getChildren());
    element.attributes['data-mx-spoiler'] = '';
    return [element];
  }
}

/// `:shortcode:` becomes an inline emote image from the user's image packs.
class EmoteSyntax extends InlineSyntax {
  final Map<String, Map<String, String>> Function()? getEmotePacks;
  Map<String, Map<String, String>>? _packs;

  EmoteSyntax(this.getEmotePacks) : super(r':(?:([-\w]+)~)?([-\w]+):');

  @override
  bool onMatch(InlineParser parser, Match match) {
    final packs = _packs ??= getEmotePacks?.call() ?? {};
    final pack = match[1] ?? '';
    final emote = match[2];
    String? mxc;
    if (pack.isEmpty) {
      for (final p in packs.values) {
        mxc = p[emote];
        if (mxc != null) break;
      }
    } else {
      mxc = packs[pack]?[emote];
    }
    if (mxc == null) {
      parser.addNode(Text(match[0]!));
      return true;
    }
    final element = Element.empty('img');
    element.attributes['data-mx-emoticon'] = '';
    element.attributes['src'] = _attr.convert(mxc);
    element.attributes['alt'] = _attr.convert(':$emote:');
    element.attributes['title'] = _attr.convert(':$emote:');
    element.attributes['height'] = '32';
    parser.addNode(element);
    return true;
  }
}

/// Full Matrix ids, room aliases and room ids become matrix.to pills.
class PillSyntax extends InlineSyntax {
  PillSyntax()
    : super(
        r'([@#!][^\s:]*:(?:[^\s]+\.\w+|[\d\.]+|\[[a-fA-F0-9:]+\])(?::\d+)?)',
      );

  @override
  bool onMatch(InlineParser parser, Match match) {
    if (match.start > 0 &&
        !RegExp(r'[\s.!?:;\(]').hasMatch(match.input[match.start - 1])) {
      parser.addNode(Text(match[0]!));
      return true;
    }
    final id = match[1]!;
    final element = Element.text('a', htmlEscape.convert(id));
    element.attributes['href'] = _attr.convert('https://matrix.to/#/$id');
    parser.addNode(element);
    return true;
  }
}

/// `@name` becomes a pill when it matches a room member. The pill reads
/// `@Display Name` when [getDisplayName] knows the member.
class MentionSyntax extends InlineSyntax {
  final String? Function(String)? getMention;
  final String? Function(String userId)? getDisplayName;

  MentionSyntax(this.getMention, {this.getDisplayName})
    : super(r'(@(?:\[[^\]:]+\]|\w+)(?:#\w+)?)');

  @override
  bool onMatch(InlineParser parser, Match match) {
    final mention = getMention?.call(match[1]!);
    if ((match.start > 0 &&
            !RegExp(r'[\s.!?:;\(]').hasMatch(match.input[match.start - 1])) ||
        mention == null) {
      parser.addNode(Text(match[0]!));
      return true;
    }
    final name = getDisplayName?.call(mention);
    final element = Element.text(
      'a',
      htmlEscape.convert(name == null ? match[1]! : '@$name'),
    );
    element.attributes['href'] = _attr.convert('https://matrix.to/#/$mention');
    parser.addNode(element);
    return true;
  }
}

const _blockTags = {
  'table',
  'pre',
  'ol',
  'ul',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'div',
};

/// Converts what the user typed (Markdown) into Matrix's
/// `org.matrix.custom.html`. Raw HTML in [text] is escaped, so users can
/// only format through Markdown.
String markdownToMatrixHtml(
  String text, {
  Map<String, Map<String, String>> Function()? getEmotePacks,
  String? Function(String)? getMention,
  String? Function(String userId)? getDisplayName,
}) {
  var html = markdownToHtml(
    text
        .replaceAllMapped(RegExp(r'<([^>]*)>'), (m) => '&lt;${m.group(1)}&gt;')
        .replaceAllMapped(
          // Keep runs of 3+ blank lines instead of collapsing them.
          RegExp(r'(\n{3,})'),
          (m) => m
              .group(0)!
              .replaceAll('\n', '<br/>')
              .replaceFirst('<br/><br/>', '\n\n'),
        ),
    extensionSet: ExtensionSet.gitHubFlavored,
    inlineSyntaxes: [
      UnderlineSyntax(),
      StrikethroughSyntax(),
      SpoilerSyntax(),
      EmoteSyntax(getEmotePacks),
      PillSyntax(),
      MentionSyntax(getMention, getDisplayName: getDisplayName),
    ],
  );

  final stripP =
      '<p>'.allMatches(html).length <= 1 &&
      !_blockTags.any((t) => html.contains('</$t>'));

  html = html.trim().replaceAll(RegExp(r'(<br />)+$'), '');
  // Single newlines are line breaks in chat, except inside code blocks.
  html = _convertNewlines(html, 'p');
  html = _convertNewlines(html, 'pre', exclude: true, replaceWith: '');
  if (stripP) html = html.replaceAll('<p>', '').replaceAll('</p>', '');
  return html;
}

String _convertNewlines(
  String html,
  String tag, {
  bool exclude = false,
  String replaceWith = '<br/>',
}) {
  final parts = html.split('$tag>');
  var convert = exclude;
  for (var i = 0; i < parts.length; i++) {
    if (convert) parts[i] = parts[i].replaceAll('\n', replaceWith);
    convert = !convert;
  }
  return parts.join('$tag>');
}
