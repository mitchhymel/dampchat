import 'dart:async';

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
// Not exported by livekit_client: tracks iOS's screen broadcast (started
// and stopped by our broadcast extension) and shows the system picker.
// ignore: implementation_imports
import 'package:livekit_client/src/managers/broadcast_manager.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'call_audio_levels.dart';
import 'call_connection.dart';
import 'call_keys.dart';
import 'call_prefs.dart';
import '../diagnostics/media_activity.dart';
import '../notifications/sound_player.dart';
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

/// Someone's raised hand: an `m.reaction` with [RoomCall.raisedHandKey]
/// on their call membership event, as Element Call sends it. Lowered by
/// redacting the reaction.
class RaisedHand {
  final String reactionEventId;
  final String membershipEventId;
  final DateTime time;
  const RaisedHand({
    required this.reactionEventId,
    required this.membershipEventId,
    required this.time,
  });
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
    this.report,
    this.receiving,
    this.heard = false,
  });

  /// Some sound from them is reaching us (or, on our own tile, our
  /// microphone is picking something up), however quiet.
  final bool heard;

  /// How their connection is doing, as their own app measured and shared
  /// it (dampchat), or as we measured it (our own tile).
  final ConnectionReport? report;

  /// How their media reaches this device.
  final ReceiveStats? receiving;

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

  /// Lit up: they're making any sound we can hear, or the call server
  /// rates them as speaking.
  bool get speaking => heard || (participant?.isSpeaking ?? false);
  bool get micOn => participant?.isMicrophoneEnabled() ?? false;

  /// How well this member's connection to the call server is doing, as the
  /// server measures it (packet loss, jitter, round trip time).
  /// The call server's verdict when it has given us one; otherwise what
  /// their app shared.
  lk.ConnectionQuality get quality {
    final server =
        participant?.connectionQuality ?? lk.ConnectionQuality.unknown;
    if (server != lk.ConnectionQuality.unknown) return server;
    final shared = report?.quality ?? lk.ConnectionQuality.unknown;
    if (shared != lk.ConnectionQuality.unknown) return shared;
    // Neither: judge from how their media reaches us.
    final r = receiving;
    return r == null
        ? lk.ConnectionQuality.unknown
        : ConnectionReport.judge(loss: r.loss, jitterMs: r.jitterMs);
  }
}

/// Our side of a MatrixRTC call in one room: our membership state event,
/// the LiveKit connections, media keys, reactions and per-user volume.
///
/// Interoperates with Element Call (and Element Web/X, which embed it).
class RoomCall extends ChangeNotifier {
  /// The call this app is in, if any. Only one at a time.
  static final active = ValueNotifier<RoomCall?>(null);

  /// Counts the call in the diagnostic log's "Media on screen" lines.
  static final _activity = MediaActivityToken(ActiveMediaKind.call);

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

  /// Raised hands by member key (`user:device`).
  final raisedHands = <String, RaisedHand>{};

  /// Our own connection, measured every few seconds.
  ConnectionReport? ownReport;

  /// What other dampchat members shared about their connection, by LiveKit
  /// identity.
  final peerReports = <String, ConnectionReport>{};

  /// How each remote participant's media reaches us, by LiveKit identity.
  final receiving = <String, ReceiveStats>{};

  /// LiveKit identities (and [ownKey] for us) with sound coming through
  /// right now, measured on this device.
  final heard = <String>{};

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
  Timer? _statsTimer;
  Timer? _levelTimer;
  bool _measuringLevels = false;
  final _levelMeter = AudioLevelMeter();
  final _ownMeter = StatsMeter();
  final _peerMeter = StatsMeter();
  int _statsRound = 0;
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
    _activity.active = true;
    unawaited(session._join(preview));
    return session;
  }

  Future<void> _join(lk.LocalVideoTrack? preview) async {
    try {
      await CallPrefs.load();
      await ScreenShareService.loadIosSupport();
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
          onOwnKeyInUse: (index) async =>
              _home?.e2eeManager?.setKeyIndex(index),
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
      _watchPrefs();
      _watchBroadcast();
      _statsTimer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _measureConnection(),
      );
      _levelTimer = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _measureLevels(),
      );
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
      ..on<lk.LocalTrackPublishedEvent>((e) {
        // iOS publishes the share later, once the broadcast starts.
        if (e.publication.source == lk.TrackSource.screenShareVideo) {
          _changed();
        }
      })
      ..on<lk.LocalTrackUnpublishedEvent>((e) {
        // Also fires when the OS or browser ends the share ("Stop sharing").
        if (e.publication.source == lk.TrackSource.screenShareVideo) {
          _onScreenShareStopped();
        }
      })
      ..on<lk.TrackE2EEStateEvent>(_onE2eeState)
      ..on<lk.DataReceivedEvent>((e) {
        if (e.topic != connectionReportTopic) return;
        final identity = e.participant?.identity ?? e.participantIdentity;
        final report = ConnectionReport.decode(e.data);
        if (identity.isEmpty || report == null) return;
        peerReports[identity] = report;
        _changed();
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
    _recoverKeys(now);
  }

  // ---------------------------------------------------------------------------
  // Media keys that stop working

  /// Remote participants (LiveKit identity) whose media can't be decrypted,
  /// and since when.
  final _undecryptable = <String, DateTime>{};

  void _onE2eeState(lk.TrackE2EEStateEvent e) {
    if (e.participant is! lk.RemoteParticipant) return;
    final identity = e.participant.identity;
    switch (e.state) {
      case lk.E2EEState.kMissingKey || lk.E2EEState.kDecryptionFailed:
        Logs().w(
          '[Call] ${e.state.name} for ${e.publication.source.name} of '
          '$identity',
        );
        _undecryptable.putIfAbsent(identity, DateTime.now);
      case lk.E2EEState.kOk || lk.E2EEState.kKeyRatcheted:
        if (_undecryptable.remove(identity) != null) {
          Logs().i('[Call] Media from $identity decrypts again');
        }
      default:
        break;
    }
  }

  /// Someone's media hasn't decrypted for a few seconds (a key that never
  /// arrived, or one LiveKit lost): re-apply their keys and ask them for
  /// theirs, instead of leaving us deaf to them until everyone rejoins.
  void _recoverKeys(DateTime now) {
    final keys = _keys;
    if (keys == null || _undecryptable.isEmpty) return;
    final present = <String>{
      for (final lkRoom in [_home, ..._remotes.values].nonNulls)
        ...lkRoom.remoteParticipants.keys,
    };
    _undecryptable.removeWhere((identity, _) => !present.contains(identity));
    for (final MapEntry(key: identity, value: since)
        in _undecryptable.entries) {
      if (now.difference(since) < const Duration(seconds: 3)) continue;
      final member = members
          .where((m) => m.backendIdentities.contains(identity))
          .firstOrNull;
      if (member != null) unawaited(keys.recover(member));
    }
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
    _syncHands();
    _keys?.noteMemberships(members);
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
      report: ownReport,
      heard: heard.contains(ownKey),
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
      final identity = participant?.identity;
      final report = identity == null ? null : peerReports[identity];
      final tile = CallTile(
        key: member.key,
        userId: member.userId,
        isLocal: false,
        member: member,
        participant: participant,
        hasKey: _keys == null || _keys!.hasKeyFrom(member),
        report: report == null || report.isStale ? null : report,
        receiving: identity == null ? null : receiving[identity],
        heard: identity != null && heard.contains(identity),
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
    final local = _home?.localParticipant;
    if (local == null) return;
    final track = _localTrack<lk.LocalAudioTrack>(lk.TrackSource.microphone);
    if (on && track == null) {
      // First time on: use the current settings, not the ones the call
      // started with.
      final created = await lk.LocalAudioTrack.create(CallPrefs.audioOptions());
      await local.publishAudioTrack(created);
      return;
    }
    await local.setMicrophoneEnabled(on);
    if (on && _micStale && track != null) {
      _micStale = false;
      await track.restartTrack(CallPrefs.audioOptions());
    }
  }

  Future<void> setCamera(bool on) async {
    cameraEnabled = on;
    _changed();
    final local = _home?.localParticipant;
    if (local == null) return;
    final track = _localTrack<lk.LocalVideoTrack>(lk.TrackSource.camera);
    if (on && track == null) {
      final created = await lk.LocalVideoTrack.createCameraTrack(
        CallPrefs.cameraOptions(),
      );
      await local.publishVideoTrack(created);
      return;
    }
    await local.setCameraEnabled(on);
    if (on && _cameraStale && track != null) {
      _cameraStale = false;
      await track.restartTrack(_cameraOptionsFor(track));
    }
  }

  T? _localTrack<T extends lk.LocalTrack>(lk.TrackSource source) {
    final local = _home?.localParticipant;
    if (local == null) return null;
    for (final pub in local.trackPublications.values) {
      final track = pub.track;
      if (pub.source == source && track is T) return track;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Settings changed during the call (the in-call settings or Settings ›
  // Voice & video): switch devices and audio processing right away.

  bool _micStale = false;
  bool _cameraStale = false;

  List<Listenable> get _audioPrefs => [
    CallPrefs.micId,
    CallPrefs.noiseSuppression,
    CallPrefs.echoCancellation,
    CallPrefs.autoGain,
  ];

  void _watchPrefs() {
    for (final n in _audioPrefs) {
      n.addListener(_onAudioPrefs);
    }
    CallPrefs.cameraId.addListener(_onCameraPrefs);
  }

  void _unwatchPrefs() {
    for (final n in _audioPrefs) {
      n.removeListener(_onAudioPrefs);
    }
    CallPrefs.cameraId.removeListener(_onCameraPrefs);
  }

  Future<void> _onAudioPrefs() async {
    final track = _localTrack<lk.LocalAudioTrack>(lk.TrackSource.microphone);
    if (track == null) return;
    if (track.muted || !micEnabled) {
      // Picked up when the microphone comes back on.
      track.currentOptions = CallPrefs.audioOptions();
      _micStale = true;
      return;
    }
    try {
      await track.restartTrack(CallPrefs.audioOptions());
    } catch (e) {
      Logs().w('[Call] Could not switch the microphone', e);
    }
  }

  lk.CameraCaptureOptions _cameraOptionsFor(lk.LocalVideoTrack track) {
    final current = track.currentOptions;
    return CallPrefs.cameraOptions(
      position: current is lk.CameraCaptureOptions
          ? current.cameraPosition
          : lk.CameraPosition.front,
    );
  }

  Future<void> _onCameraPrefs() async {
    if (CallPrefs.isPhone) return;
    final track = _localTrack<lk.LocalVideoTrack>(lk.TrackSource.camera);
    if (track == null) return;
    if (track.muted || !cameraEnabled) {
      track.currentOptions = _cameraOptionsFor(track);
      _cameraStale = true;
      return;
    }
    try {
      await track.restartTrack(_cameraOptionsFor(track));
    } catch (e) {
      Logs().w('[Call] Could not switch the camera', e);
    }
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
  /// browsers, Android, and iOS builds that carry the broadcast extension
  /// (see [ScreenShareService.iosAvailable]). Mobile browsers can't capture
  /// the screen at all.
  static bool get canShareScreen {
    if (kIsWeb) return !lk.lkPlatformIsWebMobile();
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      TargetPlatform.iOS => ScreenShareService.iosAvailable,
      _ => false,
    };
  }

  static bool get _iOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// iOS: the screen is captured by our broadcast upload extension
  /// (ios/BroadcastExtension), which runs beside the app once the person
  /// starts it in the system picker. It sends frames over a socket in the
  /// shared App Group; flutter_webrtc reads them when the screen share
  /// track is created with [lk.ScreenShareCaptureOptions.useiOSBroadcastExtension].
  static lk.ScreenShareCaptureOptions get _iosShareOptions =>
      const lk.ScreenShareCaptureOptions(
        useiOSBroadcastExtension: true,
        maxFrameRate: 15,
      );

  bool _watchingBroadcast = false;

  /// iOS: publishes the screen share when the broadcast starts and takes
  /// it down when it ends. livekit_client would do this itself in every
  /// LiveKit room we're connected to, including other members' SFUs that
  /// we only receive from, so it's told not to ([shouldPublishTrack]).
  void _watchBroadcast() {
    if (!_iOS || _watchingBroadcast) return;
    _watchingBroadcast = true;
    BroadcastManager()
      ..shouldPublishTrack = false
      ..addListener(_onBroadcastChanged);
  }

  void _unwatchBroadcast() {
    if (!_watchingBroadcast) return;
    _watchingBroadcast = false;
    BroadcastManager().removeListener(_onBroadcastChanged);
  }

  void _onBroadcastChanged() {
    // livekit_client's own listener (one per room) queues a
    // setScreenShareEnabled(false) right now, because we turned off its
    // auto-publish. Run after it, or that would unpublish our track.
    Future(() async {
      final local = _home?.localParticipant;
      if (local == null || phase == CallPhase.ended) return;
      try {
        if (BroadcastManager().isBroadcasting) {
          await local.setScreenShareEnabled(
            true,
            screenShareCaptureOptions: _iosShareOptions,
          );
        } else {
          await local.setScreenShareEnabled(false);
        }
      } catch (e, s) {
        Logs().w('[Call] Could not publish the screen broadcast', e, s);
        BroadcastManager().requestStop();
      }
      _changed();
    });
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
    if (_iOS) {
      if (!BroadcastManager().isBroadcasting) {
        // Shows iOS's "Screen Broadcast" sheet with our extension picked.
        // Sharing starts when the person taps Start Broadcast (see
        // _onBroadcastChanged); nothing happens if they close the sheet.
        await BroadcastManager().requestActivation();
        return false;
      }
      // Already broadcasting (started earlier, from Control Center).
      await local.setScreenShareEnabled(
        true,
        screenShareCaptureOptions: _iosShareOptions,
      );
      _changed();
      return screenSharing;
    }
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
    // Unpublishing closes the extension's socket, which ends the broadcast
    // too; asking directly ends it (and iOS's red indicator) sooner.
    if (_iOS) BroadcastManager().requestStop();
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
    if (event.type == EventTypes.Reaction ||
        event.type == EventTypes.Redaction) {
      _onHandEvent(event);
      return;
    }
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
    _playSound(reactionSoundFor(emoji));
    _changed();
  }

  /// Plays a call sound (`assets/sounds/call/<name>.mp3`) at the chosen
  /// reaction volume, unless reaction sounds are off.
  static void _playSound(String name) {
    if (!CallPrefs.reactionSounds.value) return;
    final volume = CallPrefs.reactionVolume.value;
    if (volume <= 0) return;
    unawaited(
      SoundPlayer.playAsset('assets/sounds/call/$name.mp3', volume: volume),
    );
  }

  /// Plays a sample reaction sound, for trying the volume out.
  static void previewReactionSound() => _playSound('generic');

  // ---------------------------------------------------------------------------
  // Connection quality
  //
  // The call server (LiveKit) rates each connection, but only tells a
  // client about itself and the people whose media it receives, and only
  // when the rating changes. So dampchat also measures its own connection
  // from WebRTC stats and shares it with everyone in the call over a
  // LiveKit data message; and measures how each person's media reaches us,
  // which works for Element Call users too.

  /// Checks who has sound coming through, a few times a second, so tiles
  /// light up for any audible sound rather than only once the call server
  /// decides someone is speaking (see [AudioLevelMeter]).
  Future<void> _measureLevels() async {
    final home = _home;
    final local = home?.localParticipant;
    if (home == null || local == null || phase != CallPhase.connected) return;
    if (_measuringLevels) return;
    _measuringLevels = true;
    try {
      final now = DateTime.now();
      final next = <String>{};
      final seen = <String>{ownKey};

      Future<List<rtc.StatsReport>> audioStats(
        lk.Participant p, {
        required bool sending,
      }) async {
        final reports = <rtc.StatsReport>[];
        for (final pub in p.audioTrackPublications) {
          final track = pub.track;
          if (pub.muted || track == null) continue;
          try {
            final stats = sending
                ? await track.sender?.getStats()
                : await track.receiver?.getStats();
            if (stats != null) reports.addAll(stats);
          } catch (_) {
            // The track went away mid-measure; next round.
          }
        }
        return reports;
      }

      if (local.isMicrophoneEnabled() &&
          _levelMeter.measure(
            ownKey,
            await audioStats(local, sending: true),
            now,
          )) {
        next.add(ownKey);
      }
      for (final lkRoom in [home, ..._remotes.values]) {
        for (final p in lkRoom.remoteParticipants.values) {
          seen.add(p.identity);
          if (_levelMeter.measure(
            p.identity,
            await audioStats(p, sending: false),
            now,
          )) {
            next.add(p.identity);
          }
        }
      }
      _levelMeter.retain(seen);
      if (phase != CallPhase.connected) return;
      if (!setEquals(next, heard)) {
        heard
          ..clear()
          ..addAll(next);
        _changed();
      }
    } finally {
      _measuringLevels = false;
    }
  }

  Future<void> _measureConnection() async {
    final home = _home;
    final local = home?.localParticipant;
    if (home == null || local == null || phase != CallPhase.connected) return;
    try {
      final sent = <rtc.StatsReport>[];
      for (final pub in local.trackPublications.values) {
        final sender = pub.track?.sender;
        if (sender != null) sent.addAll(await sender.getStats());
      }
      final received = <rtc.StatsReport>[];
      for (final lkRoom in [home, ..._remotes.values]) {
        for (final p in lkRoom.remoteParticipants.values) {
          final theirs = <rtc.StatsReport>[];
          for (final pub in p.trackPublications.values) {
            final receiver = pub.track?.receiver;
            if (receiver != null) theirs.addAll(await receiver.getStats());
          }
          receiving[p.identity] = _peerMeter.measureReceived(theirs);
          // Our connection is measured on our own call server only.
          if (identical(lkRoom, home)) received.addAll(theirs);
        }
      }
      ownReport = _ownMeter.measureOwn(
        sent: sent,
        received: received,
        serverQuality: ownQuality,
      );
      peerReports.removeWhere((_, r) => r.isStale);
      // Share it every other round (6 s), if anyone is there to see it.
      if (_statsRound++ % 2 == 0 && home.remoteParticipants.isNotEmpty) {
        await local.publishData(
          ownReport!.encode(),
          reliable: false,
          topic: connectionReportTopic,
        );
      }
      _changed();
    } catch (e) {
      Logs().v('[Call] Could not measure the connection: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Raised hands (Element Call compatible)

  /// The reaction key Element Call uses for a raised hand.
  static const raisedHandKey = '🖐️';

  static bool _isHandKey(Object? key) =>
      key is String && (key.startsWith('🖐') || key.startsWith('✋'));

  bool get handRaised => raisedHands.containsKey(ownKey);

  /// Member keys with a raised hand, first raised first.
  List<String> get handQueue {
    final keys = raisedHands.keys
        .where((k) => members.any((m) => m.key == k))
        .toList();
    keys.sort((a, b) => raisedHands[a]!.time.compareTo(raisedHands[b]!.time));
    return keys;
  }

  /// [key]'s place in the queue, from 1, or null if their hand is down.
  int? handPosition(String key) {
    final i = handQueue.indexOf(key);
    return i < 0 ? null : i + 1;
  }

  /// Whether we may lower other people's hands (redact their reaction).
  bool get canLowerOthersHands => room.canRedact;

  bool _handBusy = false;

  /// Raises our hand, or lowers it if it's up.
  Future<void> toggleHand() async {
    final eventId = _myEventId;
    if (_handBusy || eventId == null) return;
    _handBusy = true;
    try {
      final mine = raisedHands[ownKey];
      if (mine != null) {
        await lowerHand(ownKey);
        return;
      }
      // Up right away; the real event id follows.
      raisedHands[ownKey] = RaisedHand(
        reactionEventId: '',
        membershipEventId: eventId,
        time: DateTime.now(),
      );
      _changed();
      try {
        final id = await room.sendEvent({
          'm.relates_to': {
            'rel_type': RelationshipTypes.reaction,
            'event_id': eventId,
            'key': raisedHandKey,
          },
        }, type: EventTypes.Reaction);
        if (id == null) throw Exception('not sent');
        raisedHands[ownKey] = RaisedHand(
          reactionEventId: id,
          membershipEventId: eventId,
          time: raisedHands[ownKey]?.time ?? DateTime.now(),
        );
      } catch (e) {
        Logs().w('[Call] Could not raise hand', e);
        raisedHands.remove(ownKey);
      }
      _changed();
    } finally {
      _handBusy = false;
    }
  }

  /// Lowers [key]'s hand: ours, or anyone's if we can redact.
  Future<void> lowerHand(String key) async {
    final hand = raisedHands.remove(key);
    _changed();
    if (hand == null || hand.reactionEventId.isEmpty) return;
    try {
      await room.redactEvent(hand.reactionEventId);
    } catch (e) {
      Logs().w('[Call] Could not lower hand', e);
      // Still up for everyone else: show it again.
      raisedHands[key] = hand;
      _changed();
      rethrow;
    }
  }

  /// Membership event ids whose hand reactions we've looked up.
  final _handsLookedUp = <String>{};

  /// Drops hands of people who left (or rejoined: a new membership event
  /// means a fresh start, as in Element Call) and looks up hands raised
  /// before we joined.
  void _syncHands() {
    final byKey = {for (final m in members) m.key: m};
    raisedHands.removeWhere((key, hand) {
      final m = byKey[key];
      return m == null || m.eventId != hand.membershipEventId;
    });
    for (final m in members) {
      final eventId = m.eventId;
      if (eventId == null || m.key == ownKey) continue;
      if (!_handsLookedUp.add(eventId)) continue;
      unawaited(_lookUpHand(m, eventId));
    }
  }

  Future<void> _lookUpHand(CallMember member, String eventId) async {
    try {
      final resp = await client.getRelatingEventsWithRelType(
        room.id,
        eventId,
        RelationshipTypes.reaction,
        limit: 50,
      );
      Event? latest;
      for (final raw in resp.chunk) {
        if (raw.senderId != member.userId) continue;
        if (raw.unsigned?['redacted_because'] != null) continue;
        var event = Event.fromMatrixEvent(raw, room);
        if (event.type == EventTypes.Encrypted) {
          event =
              await client.encryption?.decryptRoomEvent(event, store: false) ??
              event;
        }
        if (event.type != EventTypes.Reaction) continue;
        final rel = event.content['m.relates_to'];
        if (rel is! Map || !_isHandKey(rel['key'])) continue;
        if (latest == null ||
            event.originServerTs.isAfter(latest.originServerTs)) {
          latest = event;
        }
      }
      final current = members.where((m) => m.key == member.key).firstOrNull;
      if (latest == null || current?.eventId != eventId) return;
      raisedHands.putIfAbsent(
        member.key,
        () => RaisedHand(
          reactionEventId: latest!.eventId,
          membershipEventId: eventId,
          time: latest.originServerTs,
        ),
      );
      _changed();
    } catch (e) {
      Logs().v('[Call] Could not look up raised hands: $e');
    }
  }

  /// A reaction or redaction in the room that may raise or lower a hand.
  void _onHandEvent(Event event) {
    if (!event.eventId.startsWith(r'$')) return; // Still sending.
    if (event.type == EventTypes.Redaction) {
      final target = event.redacts ?? event.content.tryGet<String>('redacts');
      if (target == null) return;
      final before = raisedHands.length;
      raisedHands.removeWhere((_, h) => h.reactionEventId == target);
      if (raisedHands.length != before) _changed();
      return;
    }
    final rel = event.content['m.relates_to'];
    if (rel is! Map ||
        rel['rel_type'] != RelationshipTypes.reaction ||
        !_isHandKey(rel['key'])) {
      return;
    }
    final member = members
        .where(
          (m) => m.eventId == rel['event_id'] && m.userId == event.senderId,
        )
        .firstOrNull;
    if (member == null) return;
    final existing = raisedHands[member.key];
    if (existing != null &&
        (existing.reactionEventId == event.eventId ||
            existing.reactionEventId.isEmpty)) {
      // Our own, already showing: keep the time we raised it.
      if (existing.reactionEventId.isEmpty) {
        raisedHands[member.key] = RaisedHand(
          reactionEventId: event.eventId,
          membershipEventId: existing.membershipEventId,
          time: existing.time,
        );
      }
      return;
    }
    raisedHands[member.key] = RaisedHand(
      reactionEventId: event.eventId,
      membershipEventId: member.eventId!,
      time: event.originServerTs,
    );
    if (member.key != ownKey) _playSound('raise_hand');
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
    _statsTimer?.cancel();
    _levelTimer?.cancel();
    _unwatchPrefs();
    _unwatchBroadcast();
    if (_iOS && BroadcastManager().isBroadcasting) {
      BroadcastManager().requestStop();
    }
    _delayTimer?.cancel();
    _expiryTimer?.cancel();
    await _stateSub?.cancel();
    await _eventSub?.cancel();
    await _decryptedSub?.cancel();

    // Element Call drops hands of people who leave; lower ours anyway so
    // it doesn't linger in the room's history as up.
    final hand = raisedHands.remove(ownKey);
    if (hand != null && hand.reactionEventId.isNotEmpty) {
      unawaited(
        room.redactEvent(hand.reactionEventId).catchError((Object e) {
          Logs().w('[Call] Could not lower hand on leaving', e);
          return null;
        }),
      );
    }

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
    if (active.value == this) {
      active.value = null;
      _activity.active = false;
    }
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

/// The sound Element Call plays for [emoji] (file name in
/// `assets/sounds/call/`); reactions without their own play "generic".
String reactionSoundFor(String emoji) => switch (reactionNames[emoji]) {
  'party' => 'party',
  'clapping' => 'clap',
  'dog' => 'dog',
  'cat' => 'cat',
  'lightbulb' => 'lightbulb',
  'crickets' => 'crickets',
  'deer' => 'deer',
  'rock' => 'rock',
  'wave' => 'wave',
  'drum' => 'baduntss',
  'bell' => 'bell',
  _ => 'generic',
};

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
