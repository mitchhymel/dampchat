import 'package:html/parser.dart' as html_parser;
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../emotes/shortcodes.dart';
import '../messages/send_failures.dart';
import 'markdown_to_html.dart';
import '../messages/guarded_content.dart';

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
}) async {
  // Our own transaction id, so a failure's reason can be shown on the
  // message (with Retry and Delete).
  final txid = room.client.generateUniqueTransactionId();
  try {
    final id = await _sendMarkdown(room, text, target, txid);
    if (id == null) {
      SendFailures.failed(txid, null, client: room.client, roomId: room.id);
    }
    return id;
  } catch (e, s) {
    Logs().w('Sending a message failed', e, s);
    SendFailures.failed(txid, e, client: room.client, roomId: room.id);
    return null;
  }
}

Future<String?> _sendMarkdown(
  Room room,
  String text,
  MessageTarget target,
  String txid,
) {
  // Slash commands (/me, /shrug, /myroomnick ...) go through the SDK.
  if (text.startsWith('/') && !text.startsWith('//')) {
    return room.sendTextEvent(
      text,
      txid: txid,
      inReplyTo: target.replyTo,
      threadRootEventId: target.threadRootId,
      threadLastEventId: target.threadLastEventId,
    );
  }
  if (text.startsWith('//')) text = text.substring(1);

  final content = formattedContent(room, text, replyTo: target.replyTo);
  final relatesTo = target.relatesTo;
  return room.sendEvent(
    GuardedContent({...content, 'm.relates_to': ?relatesTo}),
    txid: txid,
  );
}

/// The content of a text message from Markdown [text]: the typed text as
/// `body` (with Unicode `:shortcode:`s turned into their emoji), its
/// Matrix HTML as `formatted_body` when there's something to format, and
/// `m.mentions`.
Map<String, Object?> formattedContent(
  Room room,
  String text, {
  String msgtype = MessageTypes.Text,
  Event? replyTo,
}) {
  // The room's, its spaces' and the user's own custom emoji.
  final packs = text.contains(':')
      ? flatEmotePacks(availablePacks(room))
      : const <String, Map<String, String>>{};
  text = replaceUnicodeShortcodes(text, packs);
  final html = markdownToMatrixHtml(
    text,
    getEmotePacks: () => packs,
    getMention: (m) => resolveMention(room, m),
    getDisplayName: (id) =>
        room.unsafeGetUserFromMemoryOrFallback(id).calcDisplayname(),
  );
  final rendered = html_parser
      .parseFragment(html.replaceAll(RegExp(r'<br ?/?>\n?'), '\n'))
      .text;
  return {
    'msgtype': msgtype,
    'body': text,
    // Only when there's something to format. A pill can read exactly like
    // the typed text (`@mitch` for a member named mitch), so a mention
    // always needs the formatted body, or other clients show plain text.
    if (rendered != text || html.contains('href="https://matrix.to/#/')) ...{
      'format': 'org.matrix.custom.html',
      'formatted_body': html,
    },
    ...?_mentions(room, text, replyTo: replyTo),
  };
}

/// Sends an edit of [original] (one of the user's own text messages) so it
/// reads [text], per the spec's "Event replacements": the new content goes
/// in `m.new_content`, and the outer content is a `* ` fallback for clients
/// that don't show edits. [previous] is what the message showed before
/// (its latest edit), so only people newly mentioned get pinged. Replies
/// and threads stay as they were: an edit can't change relations.
Future<String?> sendMarkdownEdit(
  Room room,
  Event original,
  String text, {
  Event? previous,
}) {
  final msgtype = original.messageType == MessageTypes.Emote
      ? MessageTypes.Emote
      : original.messageType == MessageTypes.Notice
      ? MessageTypes.Notice
      : MessageTypes.Text;
  final newContent = formattedContent(room, text, msgtype: msgtype);
  return _sendEdit(room, original, newContent, previous: previous);
}

/// Sends an edit of [original] (one of the user's own image, video, audio
/// or file messages) that changes its caption to [caption], or removes it
/// when [caption] is empty. Per the spec (v1.10 media captions), the
/// replacement carries the whole media content (url or encrypted file,
/// info, filename) with `body` as the caption, or the filename when there's
/// no caption. Messages sent before captions existed have no `filename`;
/// their `body` (the file's name) becomes it.
Future<String?> sendCaptionEdit(
  Room room,
  Event original,
  String caption, {
  Event? previous,
}) {
  final newContent = captionEditContent(
    room,
    (previous ?? original).content,
    original.messageType,
    caption,
  );
  return _sendEdit(room, original, newContent, previous: previous);
}

/// The `m.new_content` of a caption edit: the media message [before] (its
/// content as last shown) with [caption] as its caption, or none when
/// [caption] is empty.
Map<String, Object?> captionEditContent(
  Room room,
  Map<String, Object?> before,
  String msgtype,
  String caption,
) {
  const dropped = {
    'body',
    'format',
    'formatted_body',
    'm.mentions',
    'm.relates_to',
    'm.new_content',
  };
  final oldFilename = before.tryGet<String>('filename');
  final oldBody = before.tryGet<String>('body');
  final filename = oldFilename != null && oldFilename.isNotEmpty
      ? oldFilename
      : oldBody != null && oldBody.trim().isNotEmpty
      ? oldBody
      : 'file';
  final media = <String, Object?>{
    for (final e in before.entries)
      if (!dropped.contains(e.key)) e.key: e.value,
    'filename': filename,
    'msgtype': msgtype,
  };
  if (caption.isEmpty) return {...media, 'body': filename};
  return {
    ...media,
    ...formattedContent(room, caption),
    // formattedContent's msgtype is m.text; keep the media's.
    'msgtype': msgtype,
  };
}

/// Sends [newContent] as a replacement of [original], with a `* ` fallback
/// and only the newly mentioned people in the outer `m.mentions`.
Future<String?> _sendEdit(
  Room room,
  Event original,
  Map<String, Object?> newContent, {
  Event? previous,
}) {
  final mentions = newContent['m.mentions'] as Map<String, Object>?;
  final before = (previous ?? original).content.tryGetMap<String, Object?>(
    'm.mentions',
  );
  final hadUsers = before?.tryGetList<String>('user_ids') ?? const [];
  final newUsers = [
    for (final u in (mentions?['user_ids'] as List<String>?) ?? const [])
      if (!hadUsers.contains(u)) u,
  ];
  final newRoom = mentions?['room'] == true && before?['room'] != true;
  final html = newContent['formatted_body'] as String?;
  return room.sendEvent({
    // For media the fallback is the whole media message with the new
    // caption, so clients that don't show edits still have the file.
    ...newContent,
    'body': '* ${newContent['body']}',
    if (html != null) ...{
      'format': 'org.matrix.custom.html',
      'formatted_body': '* $html',
    },
    // Always present (even empty), so servers don't fall back to matching
    // names in the body and ping everyone mentioned again.
    'm.mentions': {
      if (newRoom) 'room': true,
      if (newUsers.isNotEmpty) 'user_ids': newUsers,
    },
    'm.new_content': newContent,
    'm.relates_to': {
      'rel_type': RelationshipTypes.edit,
      'event_id': original.eventId,
    },
  });
}

/// `m.mentions` for [text], the way the SDK's sendTextEvent builds it. A
/// reply also mentions the replied-to message's sender.
Map<String, Object>? _mentions(Room room, String text, {Event? replyTo}) {
  final candidates = text.split('@').skip(1).expand((t) {
    if (t.startsWith('[')) {
      // `@[Display Name]`, or `@[Display Name]#1234` when two members
      // share the name (the composer's @ list inserts these).
      final m = RegExp(r'^\[[^\]]*\](?:#\d+)?').firstMatch(t);
      return {if (m != null) '@${m[0]}'};
    }
    final word = '@${t.split(RegExp(r'\s+')).first}';
    // Also without trailing punctuation ("thanks @Mitch!") and just the
    // name part ("@Mitch's"), the way the pill in formatted_body reads it.
    final trimmed = word.replaceFirst(RegExp(r'[.,!?;:)]+$'), '');
    final name = RegExp(r'^@\w+(?:#\w+)?').firstMatch(word)?[0];
    return {
      word,
      if (trimmed.length > 1) trimmed,
      if (name != null && name.length > 1) name,
    };
  });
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
        : resolveMention(room, c);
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

/// The user id the typed mention [text] (`@name`, `@[Display Name]` or
/// `@[Display Name]#1234`) means in [room], or null.
///
/// The SDK's [Room.getMention] only matches the exact display name, so
/// typing `@mitch` for a member called "Mitch", or for a member with no
/// display name set (shown as their id's localpart), sent no mention.
/// Here a case-insensitive match on the display name or the id's
/// localpart counts too, as long as it picks out exactly one member.
String? resolveMention(Room room, String text) {
  final exact = room.getMention(text);
  if (exact != null) return exact;
  if (!text.startsWith('@') || text.length < 2) return null;
  var name = text.substring(1);
  String? hash;
  final bracket = RegExp(r'^\[([^\]]*)\](?:#(\d+))?$').firstMatch(name);
  if (bracket != null) {
    name = bracket[1]!;
    hash = bracket[2];
  } else if (name.contains(RegExp(r'[\s\[\]]'))) {
    return null;
  }
  final q = name.trim().toLowerCase();
  if (q.isEmpty) return null;
  final members = room.getParticipants();

  String localpart(User u) => u.id.substring(1).split(':').first.toLowerCase();

  // A display name match wins over a localpart match, so "@alex" still
  // finds the member named Alex when someone else's id is @alex:other.
  for (final byName in [true, false]) {
    final hits = [
      for (final u in members)
        if (byName ? u.calcDisplayname().toLowerCase() == q : localpart(u) == q)
          u,
    ];
    if (hits.length == 1) return hits.single.id;
    if (hits.length > 1) {
      if (hash != null) {
        final byHash = hits.where(
          (u) => u.mentionFragments.any((f) => f.endsWith('#$hash')),
        );
        if (byHash.length == 1) return byHash.single.id;
      }
      // Several people share it: only an exact-case name is unambiguous.
      if (!byName) return null;
      final cased = hits.where((u) => u.calcDisplayname() == name);
      return cased.length == 1 ? cased.single.id : null;
    }
  }
  return null;
}
