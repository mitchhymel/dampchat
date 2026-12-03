import 'package:html/parser.dart' as html_parser;
import 'package:matrix/matrix.dart';

import 'markdown_to_html.dart';

/// Sends what the user typed in the composer. Markdown becomes the
/// message's `formatted_body` (Matrix HTML) and the typed text is the plain
/// `body`, so clients without rich text still read it fine.
Future<String?> sendMarkdownMessage(Room room, String text) {
  // Slash commands (/me, /shrug, /myroomnick ...) go through the SDK.
  if (text.startsWith('/') && !text.startsWith('//')) {
    return room.sendTextEvent(text);
  }
  if (text.startsWith('//')) text = text.substring(1);

  final html = markdownToMatrixHtml(
    text,
    getEmotePacks: () => room.getImagePacksFlat(ImagePackUsage.emoticon),
    getMention: room.getMention,
  );
  final rendered = html_parser
      .parseFragment(html.replaceAll(RegExp(r'<br ?/?>\n?'), '\n'))
      .text;
  if (rendered == text) {
    // Nothing to format: send plain text (the SDK still adds mentions).
    return room.sendTextEvent(text, parseMarkdown: false, parseCommands: false);
  }
  return room.sendEvent({
    'msgtype': MessageTypes.Text,
    'body': text,
    'format': 'org.matrix.custom.html',
    'formatted_body': html,
    ...?_mentions(room, text),
  });
}

/// `m.mentions` for [text], the way the SDK's sendTextEvent builds it.
Map<String, Object>? _mentions(Room room, String text) {
  final candidates = text
      .split('@')
      .skip(1)
      .map(
        (t) => t.startsWith('[')
            ? '@${t.split(']').first}]'
            : '@${t.split(RegExp(r'\s+')).first}',
      );
  var roomMention = false;
  final users = <String>{};
  for (final c in candidates) {
    if (c == '@room') {
      roomMention = true;
      continue;
    }
    final id = c.isValidMatrixIdStrict(strictDomainCheck: true)
        ? c
        : room.getMention(c);
    if (id != null && id != room.client.userID) users.add(id);
  }
  if (!roomMention && users.isEmpty) return null;
  return {
    'm.mentions': {
      if (roomMention) 'room': true,
      if (users.isNotEmpty) 'user_ids': users.toList(),
    },
  };
}
