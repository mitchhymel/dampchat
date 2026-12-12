import 'dart:async';

import 'package:matrix/matrix.dart';

import 'ios_push_bridge.dart';

/// iOS: shares room keys with the notification service extension
/// (ios/NotificationService), so a push for an encrypted message can show
/// its text even when dampchat isn't running.
///
/// The extension can't run the SDK, but it can decrypt Megolm itself
/// (ios/NotificationService/Megolm.swift) given the room's inbound session.
/// This hands it each session the app learns of, as a key export, through
/// the shared keychain (ios/Shared/RoomKeys.swift):
/// - room keys that arrive as to-device messages (a sender starting a new
///   session, or a key someone forwarded us);
/// - the session of every encrypted message the app sees, which covers keys
///   from key backup and sessions from before this ran;
/// - on start, the sessions of each encrypted room's latest message.
///
/// A session the sender starts while dampchat isn't running can't be shared
/// (the key reaches only the app), so the first messages in it still say
/// "Encrypted message" until the app has run once.
///
/// Only while [enabled] says so ("Show message text" on); [clear] removes
/// everything shared.
class IosRoomKeys {
  IosRoomKeys(this.client, {required this.enabled});

  final Client client;
  final bool Function() enabled;

  final _subs = <StreamSubscription>[];

  /// Sessions already handed over, as "roomId|sessionId".
  final _shared = <String>{};

  /// Sessions waiting for the next batch: roomId -> session ids.
  final _pending = <String, Set<String>>{};
  Timer? _flush;

  void start() {
    if (!IosPushBridge.isSupported || _subs.isNotEmpty) return;
    _subs
      ..add(client.onToDeviceEvent.stream.listen(_onToDevice))
      ..add(client.onTimelineEvent.stream.listen(_onTimelineEvent))
      ..add(
        client.onLoginStateChanged.stream.listen((state) {
          if (state != LoginState.loggedIn) _shared.clear();
        }),
      );
    // Rooms are loaded by the first sync.
    unawaited(
      client.onSync.stream.first.then((_) => shareRecent()).catchError((_) {}),
    );
  }

  /// Shares the latest sessions again, after something (sign-in, push
  /// turned back on, "Show message text" turned on) may have emptied the
  /// keychain.
  void shareAgain() {
    _shared.clear();
    shareRecent();
  }

  /// Queues the sessions of each encrypted room's latest message.
  void shareRecent() {
    for (final room in client.rooms) {
      if (!room.encrypted) continue;
      final event = room.lastEvent;
      if (event != null) _queueFromEvent(event);
    }
  }

  /// Forgets every shared key, here and in the keychain.
  Future<void> clear() async {
    _shared.clear();
    _pending.clear();
    _flush?.cancel();
    await IosPushBridge.clearRoomKeys();
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _flush?.cancel();
  }

  void _onToDevice(ToDeviceEvent event) {
    if (event.type != EventTypes.RoomKey &&
        event.type != EventTypes.ForwardedRoomKey) {
      return;
    }
    final roomId = event.content.tryGet<String>('room_id');
    final sessionId = event.content.tryGet<String>('session_id');
    if (roomId != null && sessionId != null) _queue(roomId, sessionId);
  }

  void _onTimelineEvent(Event event) => _queueFromEvent(event);

  void _queueFromEvent(Event event) {
    // Your own messages never notify you.
    if (event.senderId == client.userID) return;
    final source = event.originalSource;
    final content = source?.type == EventTypes.Encrypted
        ? source!.content
        : event.type == EventTypes.Encrypted
        ? event.content
        : null;
    final sessionId = content?.tryGet<String>('session_id');
    if (sessionId != null) _queue(event.roomId ?? '', sessionId);
  }

  void _queue(String roomId, String sessionId) {
    if (roomId.isEmpty || !enabled()) return;
    if (_shared.contains('$roomId|$sessionId')) return;
    (_pending[roomId] ??= {}).add(sessionId);
    // Room keys are stored a moment after their to-device event, and a
    // sync can bring many at once: batch them.
    _flush ??= Timer(const Duration(seconds: 2), () {
      _flush = null;
      unawaited(_send());
    });
  }

  Future<void> _send() async {
    final keyManager = client.encryption?.keyManager;
    if (keyManager == null || !enabled()) {
      _pending.clear();
      return;
    }
    final batch = Map.of(_pending);
    _pending.clear();
    final rooms = <String, Map<String, String>>{};
    for (final MapEntry(key: roomId, value: sessionIds) in batch.entries) {
      for (final sessionId in sessionIds) {
        try {
          final key =
              keyManager.getInboundGroupSession(roomId, sessionId) ??
              await keyManager.loadInboundGroupSession(roomId, sessionId);
          final session = key?.inboundGroupSession;
          // Not here (yet): a later message or key event queues it again.
          if (session == null) continue;
          (rooms[roomId] ??= {})[sessionId] = session.exportAtFirstKnownIndex();
        } catch (e, s) {
          Logs().w('Could not export room key for push', e, s);
        }
      }
    }
    if (rooms.isEmpty) return;
    final ok = await IosPushBridge.storeRoomKeys(rooms);
    if (ok) {
      for (final MapEntry(key: roomId, value: sessions) in rooms.entries) {
        for (final sessionId in sessions.keys) {
          _shared.add('$roomId|$sessionId');
        }
      }
    }
  }
}
