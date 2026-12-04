import 'package:html/parser.dart' as html_parser;
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import 'markdown_to_html.dart';

/// Where a new message goes: in reply to a message, into a thread, or both.
class MessageTarget {
  /// The message being replied to.
  final Event? replyTo;

  /// The thread's root event, when sending in a thread.
  final String? threadRootId;

  /// The newest event in the thread, which a thread message without an
  /// explicit reply points at for clients that don't show threads.
  final String? threadLastEventId;

  const MessageTarget({
    this.replyTo,
    this.threadRootId,
    this.threadLastEventId,
  });

  static const none = MessageTarget();

  /// The `m.relates_to` for the new message, per the spec's rich replies
  /// and threading sections. Reply fallbacks (quoting the replied-to
  /// message in the body) are no longer sent since spec v1.13.
  Map<String, Object?>? get relatesTo {
    final root = threadRootId;
    if (root != null) {
      return {
        'rel_type': RelationshipTypes.thread,
        'event_id': root,
        'is_falling_back': replyTo == null,
        'm.in_reply_to': {
          'event_id': replyTo?.eventId ?? threadLastEventId ?? root,
        },
      };
    }
    final reply = replyTo;
    if (reply == null) return null;
    return {
      'm.in_reply_to': {'event_id': reply.eventId},
    };
  }
}

/// Sends what the user typed in the composer. Markdown becomes the
/// message's `formatted_body` (Matrix HTML) and the typed text is the plain
/// `body`, so clients without rich text still read it fine.
Future<String?> sendMarkdownMessage(
  Room room,
  String text, {
  MessageTarget target = MessageTarget.none,
}) {
  // Slash commands (/me, /shrug, /myroomnick ...) go through the SDK.
  if (text.startsWith('/') && !text.startsWith('//')) {
    return room.sendTextEvent(
      text,
      inReplyTo: target.replyTo,
      threadRootEventId: target.threadRootId,
      threadLastEventId: target.threadLastEventId,
    );
  }
  if (text.startsWith('//')) text = text.substring(1);

  final html = markdownToMatrixHtml(
    text,
    // The room's, its spaces' and the user's own custom emoji.
    getEmotePacks: () => flatEmotePacks(availablePacks(room)),
    getMention: room.getMention,
  );
  final rendered = html_parser
      .parseFragment(html.replaceAll(RegExp(r'<br ?/?>\n?'), '\n'))
      .text;
  final relatesTo = target.relatesTo;
  return room.sendEvent({
    'msgtype': MessageTypes.Text,
    'body': text,
    // Only when there's something to format.
    if (rendered != text) ...{
      'format': 'org.matrix.custom.html',
      'formatted_body': html,
    },
    ...?_mentions(room, text, replyTo: target.replyTo),
    'm.relates_to': ?relatesTo,
  });
}

/// `m.mentions` for [text], the way the SDK's sendTextEvent builds it. A
/// reply also mentions the replied-to message's sender.
Map<String, Object>? _mentions(Room room, String text, {Event? replyTo}) {
  final candidates = text
      .split('@')
      .skip(1)
      .map(
        (t) => t.startsWith('[')
            ? '@${t.split(']').first}]'
            : '@${t.split(RegExp(r'\s+')).first}',
      );
  var roomMention = false;
  final users = <String>{
    if (replyTo != null && replyTo.senderId != room.client.userID)
      replyTo.senderId,
  };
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
