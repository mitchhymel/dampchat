import 'dart:async';

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'call_keys.dart';
import 'call_prefs.dart';
import 'platform/screen_share_service.dart';
import 'platform/track_volume.dart';
import 'rtc_backend.dart';
import 'rtc_membership.dart';

enum CallPhase { connecting, connected, ended }

/// A reaction showing on someone's tile for a few seconds.
class CallReaction {
  final String emoji;
  final DateTime until;
  const CallReaction(this.emoji, this.until);
}

/// One square in the call grid: a call member and, once connected, their
/// LiveKit participant. A member who shares their screen gets a second
/// tile for it ([isScreen]), like Element Call shows it.
class CallTile {
  final CallMember? member;
  final String key;
  final String userId;
  final bool isLocal;
  final lk.Participant? participant;

  /// False while we wait for this member's media key (encrypted rooms).
  final bool hasKey;

  /// This tile shows the member's screen share rather than their camera.
  final bool isScreen;

  const CallTile({
    required this.key,
    required this.userId,
    required this.isLocal,
    required this.member,
    required this.participant,
    required this.hasKey,
    this.isScreen = false,
  });

  /// The key of a member's screen share tile, from their camera tile's key.
  static String screenKey(String key) => '$key:screen';

  lk.VideoTrack? get videoTrack => videoTrackOf(
    participant,
    isScreen ? lk.TrackSource.screenShareVideo : lk.TrackSource.camera,
  );

  static lk.VideoTrack? videoTrackOf(lk.Participant? p, lk.TrackSource source) {
    if (p == null) return null;
    for (final pub in p.videoTrackPublications) {
      if (pub.source == source && !pub.muted && pub.track != null) {
        return pub.track as lk.VideoTrack;
      }
    }
    return null;
  }

  bool get speaking => participant?.isSpeaking ?? false;
  bool get micOn => participant?.isMicrophoneEnabled() ?? false;

  /// How well this member's connection to the call server is doing, as the
  /// server measures it (packet loss, jitter, round trip time).
  lk.ConnectionQuality get quality =>
      participant?.connectionQuality ?? lk.ConnectionQuality.unknown;
}

/// Our side of a MatrixRTC call in one room: our membership state event,
/// the LiveKit connections, media keys, reactions and per-user volume.
///
/// Interoperates with Element Call (and Element Web/X, which embed it).
class RoomCall extends ChangeNotifier {
  /// The call this app is in, if any. Only one at a time.
  static final active = ValueNotifier<RoomCall?>(null);

  final Room room;
  Client get client => room.client;

  CallPhase phase = CallPhase.connecting;

  /// Why the call ended, if not by our own choice (e.g. "Ann ended the
  /// call", or a connection error).
  String? endedReason;

  bool micEnabled;
  bool cameraEnabled;

  /// Phones: sound plays on the loudspeaker rather than the earpiece.
  bool speakerOn = true;

  /// The connection to our call server dropped and LiveKit is trying to
  /// get it back.
  bool reconnecting = false;

  /// Every member in the call, us included, oldest first.
  List<CallMember> members = const [];

  /// The member whose tile fills the view, by `user:device`.
  String? focusedKey;

  final reactions = <String, CallReaction>{};

  /// How loud each user plays on this device, 0 to 1 (default 1).
  final volumes = <String, double>{};

  lk.Room? _home;
  LivekitFocus? _homeFocus;

  /// Connections to other members' SFUs (members on other homeservers
  /// publish to their own server's SFU).
  final _remotes = <LivekitFocus, lk.Room>{};
  final _connecting = <LivekitFocus>{};
  final _listeners = <lk.EventsListener<lk.RoomEvent>>[];

  CallKeys? _keys;
  DelayedLeave? _delayedLeave;
  Timer? _delayTimer;
  Timer? _expiryTimer;
  Timer? _tick;
  StreamSubscription<({String roomId, StrippedStateEvent state})>? _stateSub;
  StreamSubscription<Event>? _eventSub;
  StreamSubscription<Event>? _decryptedSub;
  late final String _stateKey = callMemberStateKey(
    room,
    client.userID!,
    client.deviceID!,
  );
  String? _myEventId;
  int? _createdTs;
  int _expiryIterations = 1;
  bool _leaving = false;

  RoomCall._(
    this.room, {
    required this.micEnabled,
    required this.cameraEnabled,
  });

  String get ownKey => '${client.userID}:${client.deviceID}';

  bool get encrypted => _keys != null;

  /// Joins (or starts) the room's call. [preview] is the camera track shown
  /// on the pre-join screen, published as is so the camera doesn't blink.
  static Future<RoomCall> join(
    Room room, {
    required bool mic,
    required bool camera,
    lk.LocalVideoTrack? preview,
  }) async {
    final previous = active.value;
    if (previous != null) await previous.leave();
    final session = RoomCall._(room, micEnabled: mic, cameraEnabled: camera);
    active.value = session;
    unawaited(session._join(preview));
    return session;
  }

  Future<void> _join(lk.LocalVideoTrack? preview) async {
    try {
      await CallPrefs.load();
      speakerOn = CallPrefs.speakerphone.value;
      await CallPrefs.applyOutput(speakerphoneOn: speakerOn);
      await _loadVolumes();
      final existing = callMembersOf(room);
      final own = await ownFoci(client);
      // Publish to our homeserver's SFU; if it has none, use the one the
      // call already runs on.
      final focus = own.isNotEmpty
          ? own.first
          : existing.map((m) => m.focus).nonNulls.firstOrNull;
      if (focus == null) {
        throw const CallBackendException(
          'Your homeserver does not offer a call server (LiveKit), so '
          'calls are not available.',
        );
      }
      _homeFocus = focus;

      if (room.encrypted) {
        _keys = await CallKeys.create(
          client: client,
          room: room,
          members: () => members.where((m) => m.key != ownKey).toList(),
          onChanged: _changed,
        );
        await _keys!.start();
      }

      final access = await fetchSfuAccess(client, room, focus);
      final lkRoom = _newRoom();
      _home = lkRoom;
      await lkRoom.connect(access.url, access.jwt);
      if (_leaving) return;

      final local = lkRoom.localParticipant!;
      if (cameraEnabled) {
        if (preview != null) {
          await local.publishVideoTrack(preview);
        } else {
          await local.setCameraEnabled(true);
        }
      } else {
        await preview?.stop();
      }
      if (micEnabled) await local.setMicrophoneEnabled(true);

      // Connecting can reset the audio route on phones.
      await CallPrefs.applyOutput(speakerphoneOn: speakerOn);

      _listen();
      await _sendMembership(focus);
      if (existing.isEmpty) unawaited(_notifyCallStarted());

      phase = CallPhase.connected;
      _onMembersChanged();
    } catch (e, s) {
      Logs().w('[Call] Could not join the call', e, s);
      await preview?.stop();
      await _end(e is CallBackendException ? e.message : 'Could not join: $e');
    }
  }

  lk.Room _newRoom() {
    final keys = _keys;
    final lkRoom = lk.Room(
      roomOptions: lk.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultCameraCaptureOptions: CallPrefs.cameraOptions(),
        defaultAudioCaptureOptions: CallPrefs.audioOptions(),
        encryption: keys == null
            ? null
            : lk.E2EEOptions(keyProvider: keys.provider),
      ),
    );
    final listener = lkRoom.createListener();
    _listeners.add(listener);
    listener
      ..on<lk.TrackSubscribedEvent>((e) {
        if (e.track is lk.RemoteAudioTrack) {
          _applyVolume(e.participant, e.track as lk.RemoteAudioTrack);
        }
        _changed();
      })
      ..on<lk.LocalTrackUnpublishedEvent>((e) {
        // Also fires when the OS or browser ends the share ("Stop sharing").
        if (e.publication.source == lk.TrackSource.screenShareVideo) {
          _onScreenShareStopped();
        }
      })
      ..on<lk.RoomReconnectingEvent>((_) {
        if (identical(lkRoom, _home)) reconnecting = true;
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        if (identical(lkRoom, _home)) reconnecting = false;
      })
      ..on<lk.RoomDisconnectedEvent>((e) {
        if (identical(lkRoom, _home) && !_leaving) {
          _end('Lost connection to the call');
        }
      })
      ..on<lk.RoomEvent>((_) => _changed());
    return lkRoom;
  }

  void _listen() {
    _stateSub = client.onRoomState.stream
        .where((u) => u.roomId == room.id && u.state.type == callMemberType)
        .listen((_) => _onMembersChanged());
    _eventSub = client.onTimelineEvent.stream
        .where((e) => e.roomId == room.id)
        .listen(_onRoomEvent);
    _decryptedSub = client.onDecryptedTimelineEvent.stream
        .where((e) => e.roomId == room.id)
        .listen(_onRoomEvent);
    // Memberships expire, reactions fade: re-check now and then.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    final now = DateTime.now();
    final before = reactions.length;
    reactions.removeWhere((_, r) => r.until.isBefore(now));
    if (reactions.length != before) _changed();
    if (now.second % 15 == 0) _onMembersChanged();
  }

  // ---------------------------------------------------------------------------
  // Membership

  Map<String, Object?> _membershipContent(LivekitFocus focus) => {
    'application': 'm.call',
    'call_id': '',
    'scope': 'm.room',
    'device_id': client.deviceID,
    'expires': defaultMembershipExpiry.inMilliseconds * _expiryIterations,
    'focus_active': {'type': 'livekit', 'focus_selection': 'multi_sfu'},
    'foci_preferred': [focus.toJson(room.id)],
    'm.call.intent': 'video',
    'membershipID': ownKey,
    'created_ts': ?_createdTs,
  };

  Future<void> _sendMembership(LivekitFocus focus) async {
    // Schedule the server-side leave first, so a crash right after joining
    // doesn't leave a ghost.
    _delayedLeave ??= DelayedLeave(
      client,
      room,
      _stateKey,
      const Duration(seconds: 8),
    );
    final hasDelayed =
        _delayedLeave!.scheduled || await _delayedLeave!.schedule();
    _myEventId = await client.setRoomStateWithKey(
      room.id,
      callMemberType,
      _stateKey,
      _membershipContent(focus),
    );
    _createdTs ??= DateTime.now().millisecondsSinceEpoch;
    if (hasDelayed) {
      _delayTimer?.cancel();
      _delayTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _restartDelayedLeave(),
      );
    }
    // Push our expiry out before it lapses (long calls).
    _expiryTimer?.cancel();
    final refreshAt =
        _createdTs! +
        defaultMembershipExpiry.inMilliseconds * _expiryIterations -
        const Duration(minutes: 5).inMilliseconds;
    _expiryTimer = Timer(
      Duration(milliseconds: refreshAt - DateTime.now().millisecondsSinceEpoch),
      () {
        _expiryIterations++;
        if (!_leaving) _sendMembership(focus);
      },
    );
  }

  Future<void> _restartDelayedLeave() async {
    final delayed = _delayedLeave;
    if (delayed == null || _leaving) return;
    if (await delayed.restart()) return;
    // Gone: it fired (we were offline too long) or the server lost it.
    // Schedule a new one; if our membership is gone too, the member check
    // puts it back.
    await delayed.schedule();
  }

  Future<void> _notifyCallStarted() async {
    final eventId = _myEventId;
    if (eventId == null) return;
    try {
      await room.sendEvent({
        'm.mentions': {'room': !room.isDirectChat, 'user_ids': <String>[]},
        'notification_type': room.isDirectChat ? 'ring' : 'notification',
        'sender_ts': DateTime.now().millisecondsSinceEpoch,
        'lifetime': 30000,
        'm.relates_to': {'rel_type': 'm.reference', 'event_id': eventId},
      }, type: rtcNotificationType);
    } catch (e) {
      Logs().w('[Call] Could not send call notification', e);
    }
  }

  void _onMembersChanged() {
    if (phase == CallPhase.ended) return;
    final before = members.map((m) => m.key).toSet();
    members = callMembersOf(room);
    final after = members.map((m) => m.key).toSet();

    if (phase == CallPhase.connected && !_leaving && !after.contains(ownKey)) {
      final state = room.getState(callMemberType, _stateKey);
      final by = state?.senderId;
      if (by != null && by != client.userID) {
        final name = room
            .unsafeGetUserFromMemoryOrFallback(by)
            .calcDisplayname();
        _end('$name ended the call');
        return;
      }
      // Our own delayed leave fired (e.g. a network hiccup): rejoin.
      final focus = _homeFocus;
      if (focus != null) unawaited(_sendMembership(focus));
    }

    final left = before.difference(after)..remove(ownKey);
    if (left.isNotEmpty) {
      _keys?.membersLeft(left);
      if (focusedKey != null &&
          (left.contains(focusedKey) ||
              left.map(CallTile.screenKey).contains(focusedKey))) {
        focusedKey = null;
      }
    }
    _keys?.shareWithNewMembers();
    _keys?.applyPendingKeys();
    _updateRemoteConnections();
    _changed();
  }

  /// Connects to every SFU a member publishes on that isn't ours, and drops
  /// connections nobody uses any more.
  void _updateRemoteConnections() {
    final needed = members
        .where((m) => m.key != ownKey)
        .map((m) => m.focus)
        .nonNulls
        .where((f) => f != _homeFocus)
        .toSet();
    for (final focus in _remotes.keys.toList()) {
      if (!needed.contains(focus)) {
        _remotes.remove(focus)?.disconnect();
      }
    }
    for (final focus in needed) {
      if (_remotes.containsKey(focus) || _connecting.contains(focus)) continue;
      _connecting.add(focus);
      unawaited(() async {
        try {
          final access = await fetchSfuAccess(client, room, focus);
          final lkRoom = _newRoom();
          await lkRoom.connect(
            access.url,
            access.jwt,
            connectOptions: const lk.ConnectOptions(autoSubscribe: true),
          );
          if (_leaving) {
            await lkRoom.disconnect();
          } else {
            _remotes[focus] = lkRoom;
          }
        } catch (e) {
          Logs().w('[Call] Could not reach $focus', e);
        } finally {
          _connecting.remove(focus);
          _changed();
        }
      }());
    }
  }

  // ---------------------------------------------------------------------------
  // Tiles

  /// The tiles to show: one per member device, ours first.
  List<CallTile> get tiles {
    final participants = <String, lk.Participant>{};
    for (final lkRoom in [_home, ..._remotes.values].nonNulls) {
      participants.addAll(lkRoom.remoteParticipants);
    }
    final tiles = <CallTile>[];
    final screens = <CallTile>[];
    void addScreen(CallTile tile) {
      if (CallTile.videoTrackOf(
            tile.participant,
            lk.TrackSource.screenShareVideo,
          ) ==
          null) {
        return;
      }
      screens.add(
        CallTile(
          key: CallTile.screenKey(tile.key),
          userId: tile.userId,
          isLocal: tile.isLocal,
          member: tile.member,
          participant: tile.participant,
          hasKey: tile.hasKey,
          isScreen: true,
        ),
      );
    }

    final local = _home?.localParticipant;
    final own = CallTile(
      key: ownKey,
      userId: client.userID!,
      isLocal: true,
      member: members.where((m) => m.key == ownKey).firstOrNull,
      participant: local,
      hasKey: true,
    );
    tiles.add(own);
    addScreen(own);
    for (final member in members) {
      if (member.key == ownKey) continue;
      lk.Participant? participant;
      for (final identity in member.backendIdentities) {
        participant = participants[identity];
        if (participant != null) break;
      }
      final tile = CallTile(
        key: member.key,
        userId: member.userId,
        isLocal: false,
        member: member,
        participant: participant,
        hasKey: _keys == null || _keys!.hasKeyFrom(member),
      );
      tiles.add(tile);
      addScreen(tile);
    }
    // Screens go first: they're usually what everyone wants to see.
    return [...screens, ...tiles];
  }

  /// Screen share tiles we've seen, so a new one is focused only once.
  final _seenScreens = <String>{};

  /// Focuses someone else's screen share when it starts, unless we're
  /// already looking at someone (Element Call spotlights it too).
  void _focusNewScreens() {
    final current = tiles.where((t) => t.isScreen).map((t) => t.key).toSet();
    final fresh = current.difference(_seenScreens);
    _seenScreens
      ..removeWhere((k) => !current.contains(k))
      ..addAll(fresh);
    if (focusedKey != null && focusedKey!.endsWith(':screen')) {
      if (!current.contains(focusedKey)) focusedKey = null;
    }
    final remote = fresh.where((k) => !k.startsWith('$ownKey:'));
    if (focusedKey == null && remote.isNotEmpty) focusedKey = remote.first;
  }

  void setFocus(String? key) {
    focusedKey = key;
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Controls

  Future<void> setMic(bool on) async {
    micEnabled = on;
    _changed();
    await _home?.localParticipant?.setMicrophoneEnabled(on);
  }

  Future<void> setCamera(bool on) async {
    cameraEnabled = on;
    _changed();
    await _home?.localParticipant?.setCameraEnabled(on);
  }

  /// Phones: switches between the loudspeaker and the earpiece.
  Future<void> setSpeakerphone(bool on) async {
    speakerOn = on;
    _changed();
    await CallPrefs.applyOutput(speakerphoneOn: on);
  }

  /// How well our own connection to the call server is doing.
  lk.ConnectionQuality get ownQuality =>
      _home?.localParticipant?.connectionQuality ??
      lk.ConnectionQuality.unknown;

  Future<void> flipCamera() async {
    final track = _home?.localParticipant?.videoTrackPublications
        .where((p) => p.source == lk.TrackSource.camera)
        .firstOrNull
        ?.track;
    if (track is! lk.LocalVideoTrack) return;
    final options = track.currentOptions;
    if (options is! lk.CameraCaptureOptions) return;
    await track.setCameraPosition(options.cameraPosition.switched());
  }

  // ---------------------------------------------------------------------------
  // Screen sharing

  /// Whether this device can share its screen: desktop apps, desktop
  /// browsers and Android. iOS needs a broadcast extension we don't ship
  /// yet; mobile browsers can't capture the screen at all.
  static bool get canShareScreen {
    if (kIsWeb) return !lk.lkPlatformIsWebMobile();
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  bool get screenSharing =>
      _home?.localParticipant?.isScreenShareEnabled() ?? false;

  /// Starts sharing our screen as a LiveKit screen share track, which
  /// Element Call shows as its own tile. On desktop apps, [sourceId] is the
  /// screen or window picked (see `ScreenSelectDialog`). Returns false if
  /// the person cancelled.
  Future<bool> startScreenShare({String? sourceId}) async {
    final local = _home?.localParticipant;
    if (local == null) return false;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    if (android) {
      // Android asks for consent, then needs a foreground service of type
      // mediaProjection running before capture starts (Android 14+).
      if (!await rtc.Helper.requestCapturePermission()) return false;
      await ScreenShareService.start();
    }
    try {
      await local.setScreenShareEnabled(
        true,
        // Browsers can send a tab's or the system's sound with it.
        captureScreenAudio: kIsWeb,
        screenShareCaptureOptions: lk.ScreenShareCaptureOptions(
          sourceId: sourceId,
          maxFrameRate: 15,
        ),
      );
    } catch (e) {
      if (android) await ScreenShareService.stop();
      // The browser's picker was cancelled.
      if (kIsWeb && '$e'.contains('NotAllowedError')) return false;
      rethrow;
    }
    _changed();
    return screenSharing;
  }

  Future<void> stopScreenShare() async {
    await _home?.localParticipant?.setScreenShareEnabled(false);
    await _onScreenShareStopped();
  }

  Future<void> _onScreenShareStopped() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await ScreenShareService.stop();
    }
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Volume

  static const _volumePrefix = 'call_volume_';

  Future<void> _loadVolumes() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_volumePrefix)) continue;
      final v = prefs.getDouble(key);
      if (v != null) volumes[key.substring(_volumePrefix.length)] = v;
    }
  }

  double volumeOf(String userId) => volumes[userId] ?? 1;

  /// Sets how loud [userId] plays for us, remembered for future calls.
  Future<void> setVolume(String userId, double volume) async {
    volumes[userId] = volume;
    _changed();
    for (final tile in tiles) {
      if (tile.userId != userId || tile.participant is! lk.RemoteParticipant) {
        continue;
      }
      final p = tile.participant as lk.RemoteParticipant;
      for (final pub in p.audioTrackPublications) {
        final track = pub.track;
        if (track is lk.RemoteAudioTrack) {
          await setTrackVolume(track, volume);
        }
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (volume == 1) {
      await prefs.remove('$_volumePrefix$userId');
    } else {
      await prefs.setDouble('$_volumePrefix$userId', volume);
    }
  }

  void _applyVolume(lk.RemoteParticipant participant, lk.RemoteAudioTrack t) {
    final member = members
        .where((m) => m.backendIdentities.contains(participant.identity))
        .firstOrNull;
    if (member == null) return;
    final volume = volumeOf(member.userId);
    if (volume != 1) setTrackVolume(t, volume);
  }

  // ---------------------------------------------------------------------------
  // Reactions

  static const reactionDuration = Duration(seconds: 3);

  /// Sends a reaction that shows on our tile for everyone (Element Call's
  /// `io.element.call.reaction`).
  Future<void> sendReaction(String emoji) async {
    final eventId = _myEventId;
    if (eventId == null || reactions.containsKey(ownKey)) return;
    _showReaction(ownKey, emoji);
    try {
      await room.sendEvent({
        'm.relates_to': {'rel_type': 'm.reference', 'event_id': eventId},
        'emoji': emoji,
        'name': reactionNames[emoji] ?? 'generic',
      }, type: callReactionType);
    } catch (e) {
      Logs().w('[Call] Could not send reaction', e);
    }
  }

  void _onRoomEvent(Event event) {
    if (event.type != callReactionType) return;
    if (event.senderId == client.userID &&
        event.content['m.relates_to'] is Map &&
        (event.content['m.relates_to'] as Map)['event_id'] == _myEventId) {
      return; // Our own, already shown.
    }
    final relatesTo = event.content['m.relates_to'];
    if (relatesTo is! Map) return;
    final target = relatesTo['event_id'];
    final member = members
        .where((m) => m.eventId == target && m.userId == event.senderId)
        .firstOrNull;
    if (member == null) return;
    final emoji = event.content['emoji'];
    if (emoji is! String || emoji.trim().isEmpty) return;
    // Ignore old reactions replayed from history.
    if (DateTime.now().difference(event.originServerTs) >
        const Duration(seconds: 30)) {
      return;
    }
    _showReaction(member.key, emoji.characters.first);
  }

  void _showReaction(String key, String emoji) {
    if (reactions.containsKey(key)) return;
    reactions[key] = CallReaction(emoji, DateTime.now().add(reactionDuration));
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Leaving

  /// Leaves the call; it keeps going for everyone else.
  Future<void> leave() => _end(null);

  /// Ends the call for everyone by clearing every member's call state.
  /// dampchat and Element clients leave when their membership is removed.
  Future<void> endForAll() async {
    final others = callMembersOf(room).where((m) => m.key != ownKey).toList();
    await _end(null);
    for (final member in others) {
      try {
        await client.setRoomStateWithKey(
          room.id,
          callMemberType,
          member.stateKey,
          {},
        );
      } catch (e) {
        Logs().w('[Call] Could not remove ${member.key} from the call', e);
      }
    }
  }

  Future<void> _end(String? reason) async {
    if (phase == CallPhase.ended) return;
    _leaving = true;
    endedReason = reason;
    phase = CallPhase.ended;
    _changed();

    _tick?.cancel();
    _delayTimer?.cancel();
    _expiryTimer?.cancel();
    await _stateSub?.cancel();
    await _eventSub?.cancel();
    await _decryptedSub?.cancel();

    // Leave the Matrix call first so others see us go right away.
    final delayed = _delayedLeave;
    final sent = delayed != null && await delayed.sendNow();
    if (!sent && _createdTs != null) {
      try {
        await client.setRoomStateWithKey(
          room.id,
          callMemberType,
          _stateKey,
          {},
        );
      } catch (e) {
        Logs().w('[Call] Could not send leave', e);
      }
    }

    for (final listener in _listeners) {
      await listener.dispose();
    }
    _listeners.clear();
    for (final lkRoom in [_home, ..._remotes.values].nonNulls) {
      try {
        await lkRoom.disconnect();
        await lkRoom.dispose();
      } catch (_) {}
    }
    _remotes.clear();
    _home = null;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await ScreenShareService.stop();
    }
    await _keys?.dispose();
    if (active.value == this) active.value = null;
    _changed();
  }

  void _changed() {
    if (_disposed) return;
    if (phase == CallPhase.connected) _focusNewScreens();
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Element Call's reaction set (emoji to name), in its order. Matching
/// names make Element Call play the right sound.
const reactionNames = {
  '👍': 'thumbsup',
  '🎉': 'party',
  '👏': 'clapping',
  '🐶': 'dog',
  '🐱': 'cat',
  '💡': 'lightbulb',
  '🦗': 'crickets',
  '👎': 'thumbsdown',
  '😵‍💫': 'dizzy',
  '👌': 'ok',
  '🥰': 'heart',
  '😄': 'laugh',
  '🦌': 'deer',
  '🤘': 'rock',
  '👋': 'wave',
  '🥁': 'drum',
  '🛎️': 'bell',
};
