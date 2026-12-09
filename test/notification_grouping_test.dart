// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages

import 'package:dampchat/notifications/notification_actions.dart';
import 'package:dampchat/notifications/notification_history.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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
      expect(p.threadRootId, isNull);
    });

    test('carries the thread root', () {
      final p = NotificationPayload.parse(
        const NotificationPayload(
          '!a:x',
          eventId: r'$reply',
          threadRootId: r'$root',
        ).encode(),
      )!;
      expect(p.eventId, r'$reply');
      expect(p.threadRootId, r'$root');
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

  group('NotificationHistory', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    NotifiedMessage msg(String id, int t) => NotifiedMessage(
      eventId: id,
      senderId: '@a:x',
      senderName: 'A',
      text: id,
      time: DateTime.fromMillisecondsSinceEpoch(t),
    );

    test('returns null for a message it already has', () async {
      final history = NotificationHistory();
      expect(await history.add('!r:x', msg(r'$e', 1)), isNotNull);
      expect(await history.add('!r:x', msg(r'$e', 1)), isNull);
      expect((await history.get('!r:x')).count, 1);
    });
  });
}
