import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

import 'local_notifier.dart';
import 'notification_actions.dart';
import 'notification_prefs.dart';
import 'push/ios_push_bridge.dart';
import 'push/remote_push.dart';
import 'taskbar_badge.dart';

/// Ties notifications together for one signed-in [Client]:
/// - while the app runs, events the push rules say should notify (from
///   sync) become system notifications, unless that room is open on screen;
/// - reading a room clears its notification;
/// - on Android, UnifiedPush wakes the app when it's closed (see
///   [RemotePush]);
/// - tapping a notification opens its room ([openRoomRequests]).
class NotificationService with WidgetsBindingObserver {
  final Client client;
  final NotificationPrefs prefs = NotificationPrefs();
  late final LocalNotifier notifier = LocalNotifier(prefs);
  late final RemotePush remotePush = RemotePush(
    client: client,
    prefs: prefs,
    notifier: notifier,
    isForeground: () => _foreground,
  );

  /// Unread / in-call badge on the taskbar icon (Windows, Linux).
  late final TaskbarBadge taskbarBadge = TaskbarBadge(
    client: client,
    prefs: prefs,
  );

  /// The one instance, created in main().
  static late NotificationService instance;

  /// Room ids to open because the user tapped a notification.
  final _openRoom = StreamController<String>.broadcast();
  Stream<String> get openRoomRequests => _openRoom.stream;

  /// A tap that launched the app, before the home page was there to hear it.
  String? pendingRoomId;

  /// The room the user is looking at, set by the home page. Opening a room
  /// clears its notification, including one a background push put up.
  String? get activeRoomId => _activeRoomId;
  set activeRoomId(String? roomId) {
    _activeRoomId = roomId;
    if (roomId != null) notifier.clearRoom(roomId, force: true);
  }

  String? _activeRoomId;

  bool _background = false;
  final _subs = <StreamSubscription>[];

  NotificationService(this.client);

  bool get _foreground {
    if (_background) return false;
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// [background] is true when Android started the app only to handle a
  /// push: no UI, no sync loop, just fetch, decrypt and notify.
  Future<void> start({bool background = false}) async {
    _background = background;
    await prefs.load();
    try {
      pendingRoomId = await notifier.init(
        onOpenRoom: _requestOpen,
        onMarkRead: (roomId, eventId) => markRoomRead(client, roomId, eventId),
      );
    } catch (e, s) {
      Logs().w('Local notifications unavailable', e, s);
    }

    if (!background) {
      // Android: make sure the channel for the chosen sound exists and
      // older sound channels are gone.
      unawaited(notifier.applySoundChoice());
      WidgetsBinding.instance.addObserver(this);
      taskbarBadge.start();
      _subs
        ..add(client.onNotification.stream.listen(_onNotification))
        ..add(client.onSync.stream.listen(_onSync))
        ..add(
          client.onLoginStateChanged.stream.listen((state) {
            switch (state) {
              case LoginState.loggedIn:
                // Push can only be registered once there is a homeserver
                // and an access token, so (re)register after every login.
                if (prefs.showOnDevice) {
                  unawaited(
                    remotePush.enable().catchError((Object e, StackTrace s) {
                      Logs().w('Push registration after login failed', e, s);
                    }),
                  );
                }
              case LoginState.loggedOut:
                notifier.clearAll();
                unawaited(IosPushBridge.clearCredentials());
                // The homeserver dropped this device's pusher with the
                // device; forget it so the next login registers afresh.
                unawaited(prefs.setPushTarget());
              case LoginState.softLoggedOut:
                break;
            }
          }),
        );
      // iOS: taps on notifications the push extension put up.
      unawaited(IosPushBridge.listenForTaps(_requestOpen));
      // Android 13+ asks at runtime; it's a no-op once answered.
      unawaited(notifier.requestPermission().catchError((_) => false));
    }

    final push = remotePush.init(background: background).catchError((
      Object e,
      StackTrace s,
    ) {
      Logs().w('Remote push unavailable', e, s);
    });
    // In the background the push handlers must be in place before main()
    // returns; in the foreground don't hold up the first frame.
    if (background) await push;
  }

  void _requestOpen(String roomId) {
    pendingRoomId = roomId;
    _openRoom.add(roomId);
  }

  /// Called by the home page once it has handled [pendingRoomId].
  String? takePendingRoom() {
    final id = pendingRoomId;
    pendingRoomId = null;
    return id;
  }

  void _onNotification(Event event) {
    if (!prefs.showOnDevice) return;
    // Your own messages from another device don't notify (or make a sound).
    if (event.senderId == client.userID) return;
    if (_foreground && event.roomId == activeRoomId) return;
    notifier.showForEvent(event).catchError((Object e, StackTrace s) {
      Logs().w('Could not show notification', e, s);
    });
  }

  /// Clears notifications for rooms that have been read (here or elsewhere).
  void _onSync(SyncUpdate _) {
    for (final roomId in notifier.shownRooms) {
      final room = client.getRoomById(roomId);
      if (room == null || room.notificationCount == 0 && !room.isUnread) {
        notifier.clearRoom(roomId);
      }
    }
    _updateIosBadge();
  }

  int? _iosBadge;

  /// iOS: the app icon badge, the homeserver's unread count (pushes set it
  /// while the app is closed).
  void _updateIosBadge() {
    if (!IosPushBridge.isSupported) return;
    var count = 0;
    for (final room in client.rooms) {
      if (room.membership == Membership.invite) {
        count++;
      } else if (room.membership == Membership.join) {
        count += room.notificationCount;
      }
    }
    if (count == _iosBadge) return;
    _iosBadge = count;
    unawaited(IosPushBridge.setBadge(count));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final active = activeRoomId;
    if (active != null) notifier.clearRoom(active, force: true);
    // Pick up notifications that pushes put up while we were in the
    // background, so reading those rooms clears them too.
    notifier.refreshShown();
    // iOS: the access token may have been refreshed since the push
    // extension got it.
    if (IosPushBridge.isSupported &&
        prefs.showOnDevice &&
        remotePush.provider != null &&
        client.isLogged()) {
      unawaited(
        IosPushBridge.setCredentials(client, showPreview: prefs.showPreview),
      );
    }
  }

  /// Turns notifications on or off for this device.
  Future<void> setShowOnDevice(bool value) async {
    await prefs.setShowOnDevice(value);
    if (value) {
      await notifier.requestPermission();
      await remotePush.enable();
    } else {
      await notifier.clearAll();
      await remotePush.disable();
    }
  }

  /// "Show message content". On iOS the push extension needs it too.
  Future<void> setShowPreview(bool value) async {
    await prefs.setShowPreview(value);
    if (remotePush.provider != null && client.isLogged()) {
      await IosPushBridge.setCredentials(client, showPreview: value);
    }
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    WidgetsBinding.instance.removeObserver(this);
  }
}
