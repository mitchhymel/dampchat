import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

import 'notification_actions.dart';
import 'notification_history.dart';
import 'notification_prefs.dart';
import 'notification_sounds.dart';
import 'push/ios_push_bridge.dart';
import 'sound_player.dart';

/// Shows and clears system notifications on every platform: Android, iOS
/// and Windows through the OS, web through the browser Notifications API.
///
/// One notification per room (the id is derived from the room id). It
/// collects the room's recent messages ([NotificationHistory]) and has a
/// "Mark as read" button; reading the room clears it.
class LocalNotifier {
  final NotificationPrefs prefs;
  final NotificationHistory history = NotificationHistory();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// Rooms that currently have a notification up.
  final Set<String> _shown = {};

  /// Changes to notifications waiting their turn. Each one reads the room's
  /// history, adds to it and shows the result, so two at once (several
  /// messages in one sync, or a burst of pushes) would both start from the
  /// same history and the last one would hide the other's message.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() step) {
    final next = _queue.then((_) => step());
    _queue = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  LocalNotifier(this.prefs);

  static const _messagesChannel = AndroidNotificationDetails(
    'dampchat_messages',
    'Messages',
    channelDescription: 'New messages, mentions and invites',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.message,
    groupKey: 'dampchat.messages',
  );

  static const _callsChannel = AndroidNotificationDetails(
    'dampchat_calls',
    'Calls',
    channelDescription: 'Incoming calls',
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.call,
  );

  /// Returns what the notification that launched the app points at, if a
  /// notification launched it.
  ///
  /// [onOpenRoom] gets taps while the app runs. On Windows that includes a
  /// tap that started the app, since Windows starts it and then delivers
  /// the tap. [onMarkRead] handles the "Mark as read" button while the app is
  /// running; otherwise [notificationActionBackgroundHandler] does.
  Future<NotificationPayload?> init({
    required void Function(NotificationPayload payload) onOpenRoom,
    Future<void> Function(String roomId, String? eventId)? onMarkRead,
  }) async {
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          // Asked from Settings instead, so the prompt has context.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              _darwinMessageCategory,
              actions: [
                DarwinNotificationAction.plain(
                  markReadActionId,
                  'Mark as read',
                ),
              ],
            ),
          ],
        ),
        windows: const WindowsInitializationSettings(
          appName: 'dampchat',
          appUserModelId: 'Dampchat.Dampchat',
          guid: '9b9a8efd-09e4-4aa7-84a5-4cfe51801d67',
        ),
        web: const WebInitializationSettings(),
        linux: const LinuxInitializationSettings(defaultActionName: 'Open'),
      ),
      onDidReceiveNotificationResponse: (response) async {
        final parsed = NotificationPayload.fromResponse(response);
        if (parsed == null) return;
        final roomId = parsed.payload.roomId;
        if (parsed.action == markReadActionId) {
          await clearRoom(roomId, force: true);
          try {
            await onMarkRead?.call(roomId, parsed.payload.eventId);
          } catch (e, s) {
            Logs().w('Could not mark room read from notification', e, s);
          }
          return;
        }
        onOpenRoom(parsed.payload);
      },
      onDidReceiveBackgroundNotificationResponse:
          notificationActionBackgroundHandler,
    );

    // Remember notifications a background push left up, so reading the
    // room in the app clears them.
    await refreshShown();

    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final response = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
        final parsed = NotificationPayload.fromResponse(response);
        if (parsed != null) {
          if (parsed.action != markReadActionId) return parsed.payload;
          // Windows starts the app for a button press when it was closed.
          await clearRoom(parsed.payload.roomId, force: true);
          await onMarkRead?.call(parsed.payload.roomId, parsed.payload.eventId);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Adds rooms whose notifications are up (perhaps put there by a push
  /// handled in the background) to the ones we clear once read.
  Future<void> refreshShown() async {
    try {
      final active = await _plugin.getActiveNotifications();
      for (final n in active) {
        final roomId = NotificationPayload.parse(n.payload)?.roomId;
        if (roomId != null) _shown.add(roomId);
      }
    } catch (_) {
      // Not supported on this platform.
    }
    // iOS: ones the push extension showed.
    _shown.addAll(await IosPushBridge.deliveredRooms());
  }

  /// Whether the OS/browser lets us show notifications. Null if unknown.
  Future<bool?> hasPermission() async {
    if (kIsWeb) {
      final web = _plugin
          .resolvePlatformSpecificImplementation<
            WebFlutterLocalNotificationsPlugin
          >();
      return web?.permissionStatus == WebNotificationPermission.granted;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
      case TargetPlatform.iOS:
        final ios = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return ios?.isEnabled;
      default:
        return true;
    }
  }

  /// Asks for permission. On web this must run from a button press.
  Future<bool> requestPermission() async {
    try {
      if (kIsWeb) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  WebFlutterLocalNotificationsPlugin
                >()
                ?.requestNotificationsPermission() ??
            false;
      }
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
                  ?.requestNotificationsPermission() ??
              false;
        case TargetPlatform.iOS:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    IOSFlutterLocalNotificationsPlugin
                  >()
                  ?.requestPermissions(alert: true, badge: true, sound: true) ??
              false;
        default:
          return true;
      }
    } catch (e) {
      Logs().w('Notification permission request failed', e);
      return false;
    }
  }

  static int _idFor(String roomId) => roomId.hashCode & 0x7fffffff;

  /// The "Mark as read" button, per platform.
  static final _markReadAndroid = AndroidNotificationAction(
    markReadActionId,
    'Mark as read',
    // Handled in the background; the app doesn't open.
    showsUserInterface: false,
    cancelNotification: true,
  );

  static const _darwinMessageCategory = 'dampchat_message';

  /// Is [roomId]'s notification still up? Null when the platform can't
  /// tell us.
  Future<bool?> _isShowing(String roomId) async {
    try {
      final active = await _plugin.getActiveNotifications();
      final id = _idFor(roomId);
      return active.any(
        (n) =>
            n.id == id ||
            NotificationPayload.parse(n.payload)?.roomId == roomId,
      );
    } catch (_) {
      return null;
    }
  }

  /// The one-line preview of [event] for its room's notification, without
  /// the sender's name.
  String _previewFor(
    Event event, {
    required bool isInvite,
    required bool isCall,
  }) {
    final senderName = event.senderFromMemoryOrFallback.calcDisplayname();
    if (isInvite) return '$senderName invited you';
    if (isCall) {
      // MatrixRTC group calls notify rather than ring.
      return event.content['notification_type'] == 'notification'
          ? '$senderName started a video call'
          : '$senderName is calling';
    }
    if (event.type == EventTypes.Encrypted) return 'Encrypted message';
    return shortenPreview(
      event.calcLocalizedBody(
        const MatrixDefaultLocalizations(),
        hideReply: true,
        hideEdit: true,
        plaintextBody: true,
        removeMarkdown: true,
      ),
    );
  }

  /// Prefix of the Android channels for messages. Each sound has its own
  /// channel, because Android fixes a channel's sound when it's created.
  static const _messagesChannelPrefix = 'dampchat_messages';

  /// How the new-message sound is made for the current choice in [prefs].
  ///
  /// Android plays it through the notification channel, so it works when a
  /// push wakes the app too. Elsewhere the system notification is silent
  /// and the app plays the sound itself: Windows toasts can't play files
  /// from an unpackaged app, iOS needs sounds in specific formats and
  /// folders, and browsers have no notification sound at all.
  MessageSoundPlan get soundPlan => MessageSoundPlan.of(prefs);

  /// When the app last played a sound itself, so a burst of messages (e.g.
  /// catching up after being offline) makes one sound, not ten.
  static DateTime? _lastInAppSound;

  void _playInApp(MessageSoundPlan plan) {
    final play = plan.inApp;
    if (play == null) return;
    final now = DateTime.now();
    final last = _lastInAppSound;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _lastInAppSound = now;
    play();
  }

  /// Android: makes the channel for the chosen sound and removes channels
  /// of sounds no longer chosen, so system settings list just one
  /// "Messages" channel. Call after changing the sound.
  Future<void> applySoundChoice() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    final plan = soundPlan;
    try {
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          plan.androidChannelId,
          plan.androidChannelName,
          description: _messagesChannel.channelDescription,
          importance: _messagesChannel.importance,
          sound: plan.androidSound,
          playSound: plan.androidPlaySound,
        ),
      );
      final channels = await android.getNotificationChannels() ?? const [];
      for (final channel in channels) {
        if (channel.id.startsWith(_messagesChannelPrefix) &&
            channel.id != plan.androidChannelId) {
          await android.deleteNotificationChannel(channelId: channel.id);
        }
      }
    } catch (e, s) {
      Logs().w('Could not update notification channels', e, s);
    }
  }

  /// Shows [event] in its room's notification. Each room has one
  /// notification that collects its recent messages: it shows how many
  /// arrived since the room was last read and the last few of them, each
  /// shortened to one line ([shortenPreview]).
  Future<void> showForEvent(Event event) => _serial(() => _showForEvent(event));

  Future<void> _showForEvent(Event event) async {
    if (!prefs.showOnDevice) return;
    final room = event.room;
    final roomName = room.getLocalizedDisplayname();
    final senderName = event.senderFromMemoryOrFallback.calcDisplayname();
    final isInvite =
        event.type == EventTypes.RoomMember &&
        event.stateKey == room.client.userID;
    final isCall =
        event.type == EventTypes.CallInvite ||
        event.type.contains('call.notify') ||
        event.type.contains('rtc.notification');

    // Start a new list when the old notification is gone (swiped away, or
    // the room was read on another device while we weren't running).
    final showing = await _isShowing(room.id);
    final state = await history.add(
      room.id,
      NotifiedMessage(
        eventId: event.eventId,
        senderId: event.senderId,
        senderName: senderName,
        text: _previewFor(event, isInvite: isInvite, isCall: isCall),
        time: event.originServerTs,
      ),
      fresh: showing == false || isInvite,
    );
    // Already showing (sync and a push both delivered it): don't alert
    // again.
    if (state == null) return;
    final messages = state.messages;
    final count = state.count;
    final latest = messages.isEmpty ? null : messages.last;
    final isGroup = !room.isDirectChat && !isInvite;
    final preview = prefs.showPreview || isInvite || isCall;

    String line(NotifiedMessage m) =>
        isGroup && !isCall ? '${m.senderName}: ${m.text}' : m.text;

    final countText = count > 1 ? '$count new messages' : null;
    final String title;
    final String body;
    if (isInvite) {
      title = 'Invitation · $roomName';
      body = latest?.text ?? '$senderName invited you';
    } else if (!preview) {
      title = roomName;
      body = countText ?? 'New message';
    } else {
      title = roomName;
      // Newest last, like a chat. Platforms without a messaging layout get
      // the lines as text; they show the first few and fold the rest.
      body = messages.map(line).join('\n');
    }

    final StyleInformation style;
    if (preview && !isInvite && messages.isNotEmpty) {
      style = MessagingStyleInformation(
        const Person(name: 'You'),
        conversationTitle: isGroup ? roomName : null,
        groupConversation: isGroup,
        messages: [
          for (final m in messages)
            Message(
              m.text,
              m.time,
              Person(name: m.senderName, key: m.senderId),
            ),
        ],
      );
    } else {
      style = BigTextStyleInformation(body);
    }

    final payload = NotificationPayload(
      room.id,
      eventId: latest?.eventId,
      // Opens the thread, if the newest message is a thread reply.
      threadRootId:
          latest?.eventId == event.eventId &&
              event.relationshipType == RelationshipTypes.thread
          ? event.relationshipEventId
          : null,
    );
    final android = isCall ? _callsChannel : _messagesChannel;
    // Calls keep their own ringing channel and the system's sound.
    final sound = isCall ? null : soundPlan;
    final silent = sound?.osSilent ?? false;
    final canMarkRead = !isInvite && !isCall;
    // Windows has no separate counter, so the count goes in the title.
    final windowsTitle = countText == null || isInvite
        ? title
        : '$title · $countText';
    await _plugin.show(
      id: _idFor(room.id),
      title: kIsWeb || defaultTargetPlatform == TargetPlatform.windows
          ? windowsTitle
          : title,
      body: isInvite || !preview
          ? body
          : (latest == null ? body : line(latest)),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          sound?.androidChannelId ?? android.channelId,
          sound?.androidChannelName ?? android.channelName,
          channelDescription: android.channelDescription,
          sound: sound?.androidSound,
          playSound: sound?.androidPlaySound ?? true,
          importance: android.importance,
          priority: android.priority,
          category: android.category,
          groupKey: android.groupKey,
          styleInformation: style,
          subText: countText,
          number: count,
          when: event.originServerTs.millisecondsSinceEpoch,
          actions: canMarkRead ? [_markReadAndroid] : null,
        ),
        iOS: DarwinNotificationDetails(
          threadIdentifier: room.id,
          subtitle: countText,
          categoryIdentifier: canMarkRead ? _darwinMessageCategory : null,
          presentSound: !silent,
        ),
        linux: LinuxNotificationDetails(suppressSound: silent),
        windows: WindowsNotificationDetails(
          audio: silent ? WindowsNotificationAudio.silent() : null,
          actions: [
            if (canMarkRead)
              WindowsAction(
                content: 'Mark as read',
                arguments: NotificationPayload(
                  room.id,
                  eventId: latest?.eventId,
                  action: markReadActionId,
                ).encode(),
              ),
          ],
        ),
        web: WebNotificationDetails(
          isSilent: silent,
          actions: [
            if (canMarkRead)
              const WebNotificationAction(
                action: markReadActionId,
                title: 'Mark as read',
              ),
          ],
        ),
      ),
      payload: payload.encode(),
    );
    _shown.add(room.id);
    // iOS: this one is decrypted and grouped, so it replaces what the push
    // extension showed for the room.
    unawaited(IosPushBridge.removeDelivered(room.id));
    if (sound != null) _playInApp(sound);
  }

  /// Clears the notification for [roomId], if one is up.
  ///
  /// [force] clears it even if this isolate didn't show it (a push handled
  /// in the background did).
  Future<void> clearRoom(String roomId, {bool force = false}) =>
      _serial(() => _clearRoom(roomId, force: force));

  Future<void> _clearRoom(String roomId, {required bool force}) async {
    if (!_shown.remove(roomId) && !force) return;
    await history.clear(roomId);
    await IosPushBridge.removeDelivered(roomId);
    try {
      await _plugin.cancel(id: _idFor(roomId));
    } catch (_) {}
  }

  Iterable<String> get shownRooms => List.of(_shown);

  Future<void> clearAll() => _serial(_clearAll);

  Future<void> _clearAll() async {
    _shown.clear();
    await history.clearAll();
    await IosPushBridge.removeDelivered();
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}

/// Where the new-message sound comes from for one sound choice; see
/// [LocalNotifier.soundPlan].
class MessageSoundPlan {
  final String androidChannelId;
  final String androidChannelName;
  final AndroidNotificationSound? androidSound;
  final bool androidPlaySound;

  /// Whether the system notification should make no sound of its own
  /// (non-Android platforms).
  final bool osSilent;

  /// Plays the sound in the app (non-Android platforms), or null.
  final VoidCallback? inApp;

  const MessageSoundPlan({
    required this.androidChannelId,
    required this.androidChannelName,
    this.androidSound,
    this.androidPlaySound = true,
    this.osSilent = false,
    this.inApp,
  });

  static const _system = MessageSoundPlan(
    androidChannelId: LocalNotifier._messagesChannelPrefix,
    androidChannelName: 'Messages',
  );

  factory MessageSoundPlan.of(NotificationPrefs prefs) {
    final choice = prefs.sound;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    const prefix = LocalNotifier._messagesChannelPrefix;
    if (choice == SoundChoice.none) {
      return const MessageSoundPlan(
        androidChannelId: '${prefix}_silent',
        androidChannelName: 'Messages (no sound)',
        androidPlaySound: false,
        osSilent: true,
      );
    }
    final bundled = bundledSound(choice);
    if (bundled != null) {
      if (android) {
        return MessageSoundPlan(
          androidChannelId: '${prefix}_${bundled.id}',
          androidChannelName: 'Messages (${bundled.name})',
          androidSound: RawResourceAndroidNotificationSound(
            bundled.androidResource,
          ),
        );
      }
      return MessageSoundPlan(
        androidChannelId: prefix,
        androidChannelName: 'Messages',
        osSilent: true,
        inApp: () => SoundPlayer.playAsset(bundled.assetPath),
      );
    }
    final file = prefs.customSoundFile;
    if (choice == SoundChoice.custom && file != null) {
      if (android) {
        final uri = prefs.customSoundUri;
        // Android 9 and older: the file can't be shared with the system,
        // so the system sound plays instead.
        if (uri == null) return _system;
        return MessageSoundPlan(
          androidChannelId: '${prefix}_custom_${prefs.customSoundVersion}',
          androidChannelName: 'Messages (your sound)',
          androidSound: UriAndroidNotificationSound(uri),
        );
      }
      return MessageSoundPlan(
        androidChannelId: prefix,
        androidChannelName: 'Messages',
        osSilent: true,
        inApp: () => SoundPlayer.playFile(file),
      );
    }
    return _system;
  }
}
