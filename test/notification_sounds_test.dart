// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages

import 'dart:io';

import 'package:dampchat/notifications/local_notifier.dart';
import 'package:dampchat/notifications/notification_prefs.dart';
import 'package:dampchat/notifications/notification_sounds.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  test('every sound is bundled for Flutter and Android, with credits', () {
    final credits = File('assets/sounds/CREDITS.md').readAsStringSync();
    final ids = <String>{};
    for (final sound in notificationSounds) {
      expect(ids.add(sound.id), isTrue, reason: 'duplicate ${sound.id}');
      expect(File(sound.assetPath).existsSync(), isTrue, reason: sound.id);
      expect(
        File('android/app/src/main/res/raw/${sound.androidResource}.ogg')
            .existsSync(),
        isTrue,
        reason: sound.id,
      );
      expect(credits, contains('${sound.id}.wav'));
      // Android resource names: lowercase letters, digits, underscores.
      expect(RegExp(r'^[a-z0-9_]+$').hasMatch(sound.androidResource), isTrue);
    }
    expect(bundledSound(SoundChoice.defaultChoice), isNotNull);
  });

  group('MessageSoundPlan', () {
    setUp(
      () => SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty(),
    );
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('Android plays a bundled sound through its own channel', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final plan = MessageSoundPlan.of(NotificationPrefs());
      expect(plan.androidChannelId, 'dampchat_messages_ocean_message');
      expect(
        (plan.androidSound as RawResourceAndroidNotificationSound).sound,
        'notif_ocean_message',
      );
      expect(plan.inApp, isNull);
    });

    test('desktop silences the toast and plays the sound itself', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final plan = MessageSoundPlan.of(NotificationPrefs());
      expect(plan.osSilent, isTrue);
      expect(plan.inApp, isNotNull);
    });
    test('None is silent everywhere', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final prefs = NotificationPrefs();
      await prefs.setSound(SoundChoice.none);
      final plan = MessageSoundPlan.of(prefs);
      expect(plan.androidPlaySound, isFalse);
      expect(plan.osSilent, isTrue);
      expect(plan.inApp, isNull);
    });

    test('an upload gets a new Android channel each time', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final prefs = NotificationPrefs();
      await prefs.setCustomSound(
        name: 'beep.mp3',
        file: '/x/custom_3.mp3',
        androidUri: 'content://media/external_primary/audio/media/7',
        version: 3,
      );
      await prefs.setSound(SoundChoice.custom);
      final plan = MessageSoundPlan.of(prefs);
      expect(plan.androidChannelId, 'dampchat_messages_custom_3');
      expect(plan.androidSound, isA<UriAndroidNotificationSound>());

      // Without a system URI (Android 9 and older) the system sound plays.
      await prefs.setCustomSound(name: 'b.mp3', file: '/x/c.mp3', version: 4);
      expect(MessageSoundPlan.of(prefs).androidChannelId, 'dampchat_messages');
    });
  });
}
