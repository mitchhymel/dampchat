import 'package:dampchat/notifications/notification_actions.dart';
import 'package:dampchat/notifications/notification_history.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shortenPreview', () {
    test('keeps short text and flattens whitespace', () {
      expect(shortenPreview('hi\n\nthere   you'), 'hi there you');
    });

    test('cuts long text at a word and adds an ellipsis', () {
      final text = List.filled(40, 'word').join(' ');
      final out = shortenPreview(text);
      expect(out.length, lessThanOrEqualTo(maxPreviewLength));
      expect(out, endsWith('word…'));
    });

    test('does not split emoji', () {
      final out = shortenPreview('👍🏽' * 200, maxLength: 10);
      expect(out, '${'👍🏽' * 9}…');
    });
  });

  group('NotificationPayload', () {
    test('round trips', () {
      final p = NotificationPayload.parse(
        const NotificationPayload('!a:x', eventId: r'$e').encode(),
      )!;
      expect(p.roomId, '!a:x');
      expect(p.eventId, r'$e');
      expect(p.action, isNull);
    });

    test('reads old plain room id payloads', () {
      expect(NotificationPayload.parse('!a:x')!.roomId, '!a:x');
      expect(NotificationPayload.parse('junk'), isNull);
    });

    test('reads Android action and Windows button responses', () {
      final payload = const NotificationPayload('!a:x').encode();
      final android = NotificationPayload.fromResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: markReadActionId,
          payload: payload,
        ),
      )!;
      expect(android.action, markReadActionId);

      final windowsArgs = const NotificationPayload(
        '!a:x',
        action: markReadActionId,
      ).encode();
      final windows = NotificationPayload.fromResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          actionId: windowsArgs,
          payload: windowsArgs,
        ),
      )!;
      expect(windows.action, markReadActionId);

      final tap = NotificationPayload.fromResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: payload,
        ),
      )!;
      expect(tap.action, isNull);
    });
  });
}
