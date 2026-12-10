import 'package:dampchat/inbox/saved_messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round-trips and sorts newest saved first', () {
    final a = SavedMessage(
      roomId: '!r:x',
      eventId: r'$a',
      savedAt: DateTime.fromMillisecondsSinceEpoch(1000),
    );
    final b = SavedMessage(
      roomId: '!r:x',
      eventId: r'$b',
      threadRootId: r'$root',
      savedAt: DateTime.fromMillisecondsSinceEpoch(2000),
    );
    final parsed = parseSavedMessages(savedMessagesContent([a, b]));
    expect(parsed, [b, a]);
    expect(parsed.first.threadRootId, r'$root');
  });

  test('skips bad entries and duplicates', () {
    final parsed = parseSavedMessages({
      'saved': [
        {'room_id': '!r:x', 'event_id': r'$a', 'saved_at': 5},
        {'room_id': '!r:x', 'event_id': r'$a', 'saved_at': 9},
        {'event_id': r'$no-room'},
        'junk',
      ],
    });
    expect(parsed.map((m) => m.eventId), [r'$a']);
  });

  test('missing or malformed content is an empty list', () {
    expect(parseSavedMessages(null), isEmpty);
    expect(parseSavedMessages({'saved': 'nope'}), isEmpty);
  });

  test('caps how many are kept', () {
    final many = [
      for (var i = 0; i < maxSavedMessages + 20; i++)
        SavedMessage(
          roomId: '!r:x',
          eventId: '\$e$i',
          savedAt: DateTime.fromMillisecondsSinceEpoch(i),
        ),
    ];
    expect(
      (savedMessagesContent(many)['saved'] as List).length,
      maxSavedMessages,
    );
  });
}
