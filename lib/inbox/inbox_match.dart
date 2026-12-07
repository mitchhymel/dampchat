import 'package:matrix/matrix.dart';

/// Why a message is in the inbox.
enum InboxReason {
  /// Someone @mentioned the user by name.
  mention,

  /// Someone replied to one of the user's messages.
  reply,

  /// Someone posted in a thread the user started.
  threadReply,
}

/// What an incoming message points at, read from its content alone.
class InboxCandidate {
  /// The user is @mentioned (an `m.mentions` user id, or a pill or their
  /// Matrix ID in the text for older clients). `@room` doesn't count.
  final bool mentionsMe;

  /// The message it explicitly replies to, if any. Thread messages that
  /// only point at the previous thread message for older clients
  /// (`is_falling_back`) don't count as replies.
  final String? replyToId;

  /// The thread root, for a message in a thread.
  final String? threadRootId;

  /// Whether the message carries `m.mentions` at all. Clients that send it
  /// also put a replied-to message's sender in it, so when it's there and
  /// doesn't name the user, a reply is to someone else.
  final bool hasMentionsField;

  const InboxCandidate({
    required this.mentionsMe,
    required this.replyToId,
    required this.threadRootId,
    required this.hasMentionsField,
  });

  /// Whether this might be an inbox item, before looking up whose message
  /// it replies to.
  bool get worthChecking =>
      mentionsMe || replyToId != null || threadRootId != null;
}

/// Reads [content] (a message's content) for anything that could put it in
/// [me]'s inbox. Returns null for messages that can't: edits, and ones with
/// no mention, reply or thread.
InboxCandidate? inboxCandidate(Map<String, Object?> content, String me) {
  final relatesTo = content.tryGetMap<String, Object?>('m.relates_to');
  final relType = relatesTo?.tryGet<String>('rel_type');
  // An edit isn't a new message; the original was already looked at.
  if (relType == RelationshipTypes.edit) return null;

  final mentions = content.tryGetMap<String, Object?>('m.mentions');
  final bool mentionsMe;
  if (mentions != null) {
    mentionsMe = mentions.tryGetList<String>('user_ids')?.contains(me) ?? false;
  } else {
    mentionsMe = _legacyMention(content, me);
  }

  final isThread = relType == RelationshipTypes.thread;
  final threadRoot = isThread ? relatesTo?.tryGet<String>('event_id') : null;
  final inReplyTo = relatesTo
      ?.tryGetMap<String, Object?>('m.in_reply_to')
      ?.tryGet<String>('event_id');
  final fallingBack =
      isThread && (relatesTo?.tryGet<bool>('is_falling_back') ?? false);
  final replyTo = fallingBack ? null : inReplyTo;

  final candidate = InboxCandidate(
    mentionsMe: mentionsMe,
    replyToId: replyTo,
    threadRootId: threadRoot,
    hasMentionsField: mentions != null,
  );
  return candidate.worthChecking ? candidate : null;
}

/// Older clients send no `m.mentions`: look for a pill linking to [me] in
/// the HTML, or the full Matrix ID in the text.
bool _legacyMention(Map<String, Object?> content, String me) {
  final html = content.tryGet<String>('formatted_body');
  if (html != null) {
    final lower = html.toLowerCase();
    final id = me.toLowerCase();
    if (lower.contains('matrix.to/#/$id') ||
        lower.contains(
          'matrix.to/#/${Uri.encodeComponent(me).toLowerCase()}',
        ) ||
        lower.contains('matrix:u/${id.substring(1)}')) {
      return true;
    }
  }
  final body = content.tryGet<String>('body');
  return body != null && body.contains(me);
}

/// Decides the inbox reason for a candidate once the senders of the message
/// it replies to and of its thread root are known (null when unknown).
/// A direct reply wins over a mention, since replies mention the sender of
/// the replied-to message too.
InboxReason? inboxReason(
  InboxCandidate candidate, {
  required String me,
  String? replyToSender,
  String? threadRootSender,
}) {
  if (candidate.replyToId != null && replyToSender == me) {
    return InboxReason.reply;
  }
  if (candidate.mentionsMe) return InboxReason.mention;
  if (candidate.threadRootId != null && threadRootSender == me) {
    return InboxReason.threadReply;
  }
  return null;
}
