import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

import '../lists/room_lists.dart';
import 'local_notifier.dart';
import 'notification_actions.dart';
import 'notification_prefs.dart';
import 'push/ios_push_bridge.dart';
import 'push/ios_room_keys.dart';
import 'push/remote_push.dart';
import 'taskbar_badge.dart';

/// Ties notifications together for one signed-in [Client]:
/// - while the app runs, events the push rules say should notify (from
///   sync) become system notifications, unless that room is open on screen;
/// - reading a room clears its notification;
/// - on Android, UnifiedPush wakes the app when it's closed (see
///   [RemotePush]);
/// - tapping a notification opens its room, or its thread
///   ([openRoomRequests]), and on Windows and Linux brings the window to
///   the front.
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

  /// iOS: room keys for the push extension, so pushed encrypted messages
  /// show their text.
  late final IosRoomKeys iosRoomKeys = IosRoomKeys(
    client,
    enabled: () => prefs.showOnDevice && prefs.showPreview,
  );

  /// Unread / in-call badge on the taskbar icon (Windows, Linux).
  late final TaskbarBadge taskbarBadge = TaskbarBadge(
    client: client,
    prefs: prefs,
  );

  /// The one instance, created in main().
  static late NotificationService instance;

  /// Rooms (and threads) to open because the user tapped a notification.
  final _openRoom = StreamController<NotificationPayload>.broadcast();
  Stream<NotificationPayload> get openRoomRequests => _openRoom.stream;

  /// A tap that launched the app, before the home page was there to hear it.
  NotificationPayload? pendingOpen;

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
      final launch = await notifier.init(
        onOpenRoom: _requestOpen,
        onMarkRead: (roomId, eventId) => markRoomRead(client, roomId, eventId),
      );
      // Windows may already have delivered the tap that started the app.
      if (launch != null) pendingOpen = launch;
    } catch (e, s) {
      Logs().w('Local notifications unavailable', e, s);
    }

    if (!background) {
      // Android: make sure the channel for the chosen sound exists and
      // older sound channels are gone.
      unawaited(notifier.applySoundChoice());
      WidgetsBinding.instance.addObserver(this);
      taskbarBadge.start();
      iosRoomKeys.start();
      _subs
        ..add(client.onNotification.stream.listen(_onNotification))
        ..add(client.onSync.stream.listen(_onSync))
        ..add(
          client.onLoginStateChanged.stream.listen((state) {
            switch (state) {
              case LoginState.loggedIn:
                iosRoomKeys.shareAgain();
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
      unawaited(
        IosPushBridge.listenForTaps(
          (roomId) => _requestOpen(NotificationPayload(roomId)),
        ),
      );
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

  void _requestOpen(NotificationPayload payload) {
    pendingOpen = payload;
    _openRoom.add(payload);
    unawaited(_bringWindowToFront());
  }

  static const _appChannel = MethodChannel('dampchat/app');

  /// Windows and Linux: a click on a notification doesn't raise the window
  /// by itself (phones and browsers open the app for us). Restores it if
  /// it's minimized and puts it in front.
  Future<void> _bringWindowToFront() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.windows &&
        defaultTargetPlatform != TargetPlatform.linux) {
      return;
    }
    try {
      await _appChannel.invokeMethod<void>('focusWindow');
    } catch (e) {
      Logs().w('Could not bring the window to the front', e);
    }
  }

  /// Called by the home page once it has handled [pendingOpen].
  NotificationPayload? takePendingOpen() {
    final open = pendingOpen;
    pendingOpen = null;
    return open;
  }

  void _onNotification(Event event) {
    if (!prefs.showOnDevice) return;
    // Your own messages from another device don't notify (or make a sound).
    if (event.senderId == client.userID) return;
    // Servers don't notify for these; only one with changed push rules would.
    if (isListsEvent(event)) return;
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
      // Turning push off cleared the keys the push extension had.
      iosRoomKeys.shareAgain();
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
    if (value) {
      iosRoomKeys.shareAgain();
    } else {
      await iosRoomKeys.clear();
    }
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    iosRoomKeys.dispose();
    WidgetsBinding.instance.removeObserver(this);
  }
}
