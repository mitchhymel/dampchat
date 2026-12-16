import 'package:dampchat/messages/guarded_content.dart';
import 'package:dampchat/messages/send_failures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

void main() {
  group('transient send failures', () {
    test('the SDK giving up without a server answer is transient', () {
      expect(describeSendError(null).transient, isTrue);
    });

    test('rate limits and server trouble are transient', () {
      expect(
        describeSendError(
          MatrixException.fromJson({'errcode': 'M_LIMIT_EXCEEDED'}),
        ).transient,
        isTrue,
      );
      expect(describeSendError(null, uploadStatus: 503).transient, isTrue);
    });

    test('an expired access token is transient', () {
      final f = describeSendError(
        MatrixException.fromJson({
          'errcode': 'M_UNKNOWN_TOKEN',
          'error': 'Access token has expired',
          'soft_logout': true,
        }),
      );
      expect(f.transient, isTrue);
      expect(f.reason, contains('renewed'));
    });

    test('refusals are not sent again on their own', () {
      expect(
        describeSendError(
          MatrixException.fromJson({'errcode': 'M_FORBIDDEN', 'error': 'no'}),
        ).transient,
        isFalse,
      );
      expect(
        describeSendError(
          MatrixException.fromJson({'errcode': 'M_UNKNOWN_TOKEN'}),
        ).transient,
        isFalse,
      );
      expect(describeSendError(null, uploadStatus: 413).transient, isFalse);
    });

    test('transient failures are handed to AutoResend once', () {
      SendFailures.failed('tx-a', null, roomId: '!r');
      SendFailures.failed(
        'tx-b',
        MatrixException.fromJson({'errcode': 'M_FORBIDDEN', 'error': ''}),
        roomId: '!r',
      );
      expect(SendFailures.takeTransient(), [('tx-a', '!r')]);
      expect(SendFailures.takeTransient(), isEmpty);
    });
  });

  group('GuardedContent', () {
    test('keeps its keys when something tries to empty it', () {
      final content = GuardedContent({'msgtype': 'm.text', 'body': 'hi'});
      content.removeWhere((_, _) => true);
      content.clear();
      content.remove('body');
      expect(content, {'msgtype': 'm.text', 'body': 'hi'});
    });

    test('still takes new keys and encodes like a map', () {
      final content = GuardedContent({'body': 'hi'});
      content['m.relates_to'] = {'event_id': r'$x'};
      expect(content.keys, ['body', 'm.relates_to']);
      expect(Map<String, Object?>.of(content), {
        'body': 'hi',
        'm.relates_to': {'event_id': r'$x'},
      });
    });

    test('an emptied message is recognised', () {
      expect(isEmptiedMessage(EventTypes.Message, {}), isTrue);
      expect(isEmptiedMessage(EventTypes.Message, {'body': 'x'}), isFalse);
      expect(isEmptiedMessage(EventTypes.Reaction, {}), isFalse);
    });
  });
}
