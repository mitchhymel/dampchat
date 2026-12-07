import 'package:dampchat/inbox/inbox_match.dart';
import 'package:flutter_test/flutter_test.dart';

const me = '@me:example.org';

InboxReason? reasonFor(
  Map<String, Object?> content, {
  String? replyToSender,
  String? rootSender,
}) {
  final c = inboxCandidate(content, me);
  if (c == null) return null;
  return inboxReason(
    c,
    me: me,
    replyToSender: replyToSender,
    threadRootSender: rootSender,
  );
}

void main() {
  test('m.mentions naming me is a mention', () {
    expect(
      reasonFor({
        'body': 'hi Me',
        'm.mentions': {
          'user_ids': [me],
        },
      }),
      InboxReason.mention,
    );
  });

  test('@room alone is not a mention', () {
    expect(
      inboxCandidate({
        'body': '@room hello',
        'm.mentions': {'room': true},
      }, me),
      isNull,
    );
  });

  test('m.mentions wins over the text', () {
    // The text names me, but the sender said it mentions nobody.
    expect(
      inboxCandidate({
        'body': 'ping $me',
        'm.mentions': <String, Object?>{},
      }, me),
      isNull,
    );
  });

  test('older clients: a pill or my ID in the text', () {
    expect(
      reasonFor({
        'body': 'Me: look',
        'format': 'org.matrix.custom.html',
        'formatted_body': '<a href="https://matrix.to/#/$me">Me</a>: look',
      }),
      InboxReason.mention,
    );
    expect(
      reasonFor({
        'body': 'x',
        'formatted_body':
            '<a href="https://matrix.to/#/%40me%3Aexample.org">Me</a>',
      }),
      InboxReason.mention,
    );
    expect(reasonFor({'body': 'cc $me'}), InboxReason.mention);
    expect(inboxCandidate({'body': 'cc @someone:example.org'}, me), isNull);
  });

  test('a reply to my message is a reply, not a mention', () {
    final content = {
      'body': 'agreed',
      'm.mentions': {
        'user_ids': [me],
      },
      'm.relates_to': {
        'm.in_reply_to': {'event_id': r'$mine'},
      },
    };
    expect(reasonFor(content, replyToSender: me), InboxReason.reply);
    // Unknown parent: still in the inbox, as a mention.
    expect(reasonFor(content), InboxReason.mention);
  });

  test("a reply to someone else's message is not in the inbox", () {
    expect(
      reasonFor({
        'body': 'agreed',
        'm.relates_to': {
          'm.in_reply_to': {'event_id': r'$theirs'},
        },
      }, replyToSender: '@other:example.org'),
      isNull,
    );
  });

  test('edits are skipped', () {
    expect(
      inboxCandidate({
        'body': '* hi',
        'm.mentions': {
          'user_ids': [me],
        },
        'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$x'},
      }, me),
      isNull,
    );
  });

  group('threads', () {
    Map<String, Object?> threadMessage({required bool fallingBack}) => {
      'body': 'more',
      'm.relates_to': {
        'rel_type': 'm.thread',
        'event_id': r'$root',
        'is_falling_back': fallingBack,
        'm.in_reply_to': {'event_id': r'$previous'},
      },
    };

    test('a message in my thread', () {
      final c = inboxCandidate(threadMessage(fallingBack: true), me)!;
      expect(c.threadRootId, r'$root');
      // The fallback reply isn't a real reply.
      expect(c.replyToId, isNull);
      expect(
        reasonFor(threadMessage(fallingBack: true), rootSender: me),
        InboxReason.threadReply,
      );
    });

    test("a message in someone else's thread", () {
      expect(
        reasonFor(
          threadMessage(fallingBack: true),
          rootSender: '@other:example.org',
        ),
        isNull,
      );
    });

    test('an explicit reply to me inside a thread', () {
      final c = inboxCandidate(threadMessage(fallingBack: false), me)!;
      expect(c.replyToId, r'$previous');
      expect(
        reasonFor(
          threadMessage(fallingBack: false),
          replyToSender: me,
          rootSender: '@other:example.org',
        ),
        InboxReason.reply,
      );
    });
  });
}
