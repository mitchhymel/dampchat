import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:matrix/matrix.dart';

/// MatrixRTC (MSC4143) call membership, in the state event form that Element
/// Call, Element Web and Element X read and write. One state event per call
/// participant device; an empty content means that device left.
const callMemberType = 'org.matrix.msc3401.call.member';

/// Per-participant media keys, sent to each call device as an encrypted
/// to-device message (Element Call's legacy and stable names).
const callKeysType = 'io.element.call.encryption_keys';
const rtcKeyType = 'm.rtc.encryption_key';

/// dampchat only: "I can't decrypt your media, send me your key again".
/// Sent encrypted to one call device; dampchat answers with its current
/// key. Other clients ignore it.
const callKeyRequestType = 'com.dampchat.call.key_request';

/// A short-lived reaction shown on the sender's call tile (Element Call).
const callReactionType = 'io.element.call.reaction';

/// Sent when a call starts so other clients can notify or ring (MSC4075).
const rtcNotificationType = 'org.matrix.msc4075.rtc.notification';

/// `.well-known/matrix/client` key listing the homeserver's call backends.
const rtcFociWellKnownKey = 'org.matrix.msc4143.rtc_foci';

/// Memberships are only trusted for this long after they were created, in
/// case the leave never arrived (crash without a delayed leave event).
const defaultMembershipExpiry = Duration(hours: 4);

/// A LiveKit SFU reachable through an lk-jwt-service (MSC4195, legacy form).
class LivekitFocus {
  final String serviceUrl;
  final String? alias;

  const LivekitFocus(this.serviceUrl, {this.alias});

  static LivekitFocus? fromJson(Object? json) {
    if (json is! Map) return null;
    final type = json['type'];
    final url = json['livekit_service_url'];
    if ((type != 'livekit' && type != 'm.livekit') || url is! String) {
      return null;
    }
    if (url.isEmpty) return null;
    final alias = json['livekit_alias'];
    return LivekitFocus(
      url.endsWith('/') ? url.substring(0, url.length - 1) : url,
      alias: alias is String ? alias : null,
    );
  }

  Map<String, Object?> toJson(String roomId) => {
    'type': 'livekit',
    'livekit_service_url': serviceUrl,
    'livekit_alias': alias ?? roomId,
  };

  @override
  bool operator ==(Object other) =>
      other is LivekitFocus && other.serviceUrl == serviceUrl;

  @override
  int get hashCode => serviceUrl.hashCode;

  @override
  String toString() => 'LivekitFocus($serviceUrl)';
}

/// One device in a room's call, read from its call member state event.
class CallMember {
  final String userId;
  final String deviceId;
  final String stateKey;
  final String? eventId;
  final int createdTs;
  final int expiresTs;
  final String? membershipId;
  final List<LivekitFocus> foci;

  CallMember({
    required this.userId,
    required this.deviceId,
    required this.stateKey,
    required this.eventId,
    required this.createdTs,
    required this.expiresTs,
    required this.membershipId,
    required this.foci,
  });

  /// `user:device`, which is also the LiveKit identity when the token came
  /// from the legacy `/sfu/get` endpoint.
  String get key => '$userId:$deviceId';

  /// The id other members use to address this membership's media keys.
  String get memberId => membershipId ?? key;

  /// Where this member publishes its media (their first preferred focus).
  LivekitFocus? get focus => foci.isEmpty ? null : foci.first;

  bool isExpired([DateTime? now]) =>
      (now ?? DateTime.now()).millisecondsSinceEpoch > expiresTs;

  /// Every LiveKit identity this member could have on the SFU, depending on
  /// which lk-jwt-service endpoint issued their token.
  late final List<String> backendIdentities = [
    key,
    _hashIdentity([userId, deviceId, memberId]),
    _hashIdentity([userId, memberId]),
  ];

  static String _hashIdentity(List<String> parts) {
    final digest = sha256.convert(utf8.encode(jsonEncode(parts)));
    return base64.encode(digest.bytes).replaceAll('=', '');
  }

  /// Parses a call member state event. Returns null for leaves, other
  /// applications, malformed content, or events without a sender.
  static CallMember? fromState(StrippedStateEvent state) {
    final content = state.content;
    if (content.isEmpty) return null;
    if (content['application'] != 'm.call') return null;
    // Only the room-wide call ("" call id, "m.room" scope).
    if ((content['call_id'] ?? '') != '') return null;
    final scope = content['scope'];
    if (scope != null && scope != 'm.room') return null;
    final deviceId = content['device_id'];
    if (deviceId is! String || deviceId.isEmpty) return null;
    final userId = state.senderId;
    if (userId.isEmpty) return null;

    final foci = <LivekitFocus>[];
    final preferred = content['foci_preferred'];
    if (preferred is List) {
      for (final f in preferred) {
        final focus = LivekitFocus.fromJson(f);
        if (focus != null) foci.add(focus);
      }
    }

    final event = state is Event ? state : null;
    final originTs =
        event?.originServerTs.millisecondsSinceEpoch ??
        DateTime.now().millisecondsSinceEpoch;
    final created = content['created_ts'];
    final createdTs = created is int ? created : originTs;
    final expires = content['expires'];
    final expiresTs =
        createdTs +
        (expires is int ? expires : defaultMembershipExpiry.inMilliseconds);
    final membershipId = content['membershipID'];

    return CallMember(
      userId: userId,
      deviceId: deviceId,
      stateKey: state.stateKey ?? '',
      eventId: event?.eventId,
      createdTs: createdTs,
      expiresTs: expiresTs,
      membershipId: membershipId is String && membershipId.isNotEmpty
          ? membershipId
          : null,
      foci: foci,
    );
  }
}

/// The room's current call members, oldest first. Expired memberships are
/// dropped.
List<CallMember> callMembersOf(Room room) {
  final states = room.states[callMemberType];
  if (states == null) return const [];
  final now = DateTime.now();
  final members = <CallMember>[];
  for (final state in states.values) {
    final member = CallMember.fromState(state);
    if (member == null || member.isExpired(now)) continue;
    members.add(member);
  }
  members.sort((a, b) => a.createdTs.compareTo(b.createdTs));
  return members;
}

/// Whether a call is going on in the room right now.
bool hasOngoingCall(Room room) => callMembersOf(room).isNotEmpty;

/// The state key for our own membership. Rooms without owned state
/// (MSC3757/MSC3779) need the leading underscore, or the server rejects a
/// state key that starts with someone's user ID.
String callMemberStateKey(Room room, String userId, String deviceId) {
  final key = '${userId}_${deviceId}_m.call';
  final version =
      room
          .getState(EventTypes.RoomCreate)
          ?.content
          .tryGet<String>('room_version') ??
      '1';
  if (RegExp(r'^org\.matrix\.msc(3757|3779)\b').hasMatch(version)) return key;
  return '_$key';
}

/// Whether we may write our own call membership in this room. Rooms created
/// by Element (and by dampchat) lower this event's power level to 0.
bool canJoinCalls(Room room) => room.canChangeStateEvent(callMemberType);

/// Whether the user may end the call for everyone, by clearing every
/// member's call state. Limited to moderators.
bool canEndCallForAll(Room room) =>
    canJoinCalls(room) && room.ownPowerLevel.level >= 50;

/// Power levels for new rooms that let every member take part in calls, as
/// Element does. Without it, the call member event falls under
/// `state_default` (moderators only).
Map<String, Object?> callPowerLevelOverride() => {
  'events': {callMemberType: 0},
};

/// Lets everyone in an existing room take part in calls.
Future<void> allowCallsForEveryone(Room room) async {
  final content = Map<String, Object?>.from(
    room.getState(EventTypes.RoomPowerLevels)?.content ?? {},
  );
  final events = Map<String, Object?>.from(
    content['events'] as Map? ?? const {},
  );
  events[callMemberType] = 0;
  content['events'] = events;
  await room.client.setRoomStateWithKey(
    room.id,
    EventTypes.RoomPowerLevels,
    '',
    content,
  );
}

/// Whether ordinary members (default user level) may join calls here.
bool callsOpenToEveryone(Room room) {
  final content = room.getState(EventTypes.RoomPowerLevels)?.content;
  if (content == null) return true;
  final events = content['events'];
  final needed = events is Map && events[callMemberType] is int
      ? events[callMemberType] as int
      : (content['state_default'] is int
            ? content['state_default'] as int
            : 50);
  final usersDefault = content['users_default'] is int
      ? content['users_default'] as int
      : 0;
  return needed <= usersDefault;
}
