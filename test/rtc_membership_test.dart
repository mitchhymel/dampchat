import 'package:dampchat/calls/rtc_membership.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

/// An Element Call (compatibility mode) membership, as on the wire.
Map<String, Object?> elementCallContent({int? createdTs, int? expires}) => {
  'application': 'm.call',
  'call_id': '',
  'scope': 'm.room',
  'device_id': 'DEVICE123',
  'expires': ?expires,
  'created_ts': ?createdTs,
  'focus_active': {'type': 'livekit', 'focus_selection': 'multi_sfu'},
  'foci_preferred': [
    {
      'type': 'livekit',
      'livekit_service_url': 'https://livekit-jwt.call.matrix.org/',
      'livekit_alias': '!room:example.com',
    },
  ],
  'm.call.intent': 'video',
  'membershipID': '@alice:example.com:DEVICE123',
};

StrippedStateEvent state(Map<String, Object?> content) => StrippedStateEvent(
  type: callMemberType,
  content: content,
  senderId: '@alice:example.com',
  stateKey: '_@alice:example.com_DEVICE123_m.call',
);

void main() {
  test('parses an Element Call membership', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    final member = CallMember.fromState(
      state(elementCallContent(createdTs: now, expires: 3600000)),
    )!;
    expect(member.userId, '@alice:example.com');
    expect(member.deviceId, 'DEVICE123');
    expect(member.key, '@alice:example.com:DEVICE123');
    expect(
      member.focus,
      const LivekitFocus('https://livekit-jwt.call.matrix.org'),
    );
    expect(member.expiresTs, now + 3600000);
    expect(member.isExpired(), isFalse);
  });

  test('empty content and other applications are not members', () {
    expect(CallMember.fromState(state({})), isNull);
    expect(
      CallMember.fromState(
        state({...elementCallContent(), 'application': 'io.element.game'}),
      ),
      isNull,
    );
    expect(
      CallMember.fromState(state({...elementCallContent(), 'call_id': 'x'})),
      isNull,
    );
  });

  test('old memberships expire', () {
    final member = CallMember.fromState(
      state(
        elementCallContent(
          createdTs: DateTime.now()
              .subtract(const Duration(hours: 5))
              .millisecondsSinceEpoch,
        ),
      ),
    )!;
    expect(member.isExpired(), isTrue);
  });

  test('LiveKit identities match lk-jwt-service', () {
    final member = CallMember(
      userId: '@alice:example.com',
      deviceId: 'DEVICE123',
      stateKey: '',
      eventId: null,
      createdTs: 0,
      expiresTs: 0,
      membershipId: 'memberABC',
      foci: const [],
    );
    // /sfu/get identity.
    expect(member.backendIdentities[0], '@alice:example.com:DEVICE123');
    // lk-jwt-service's test vector for legacy_livekit_identity_for.
    expect(
      member.backendIdentities[1],
      'J+T45tGruxc+HrUOqJJlyQSV33m728Cme4+vt8/SWrU',
    );
  });

  test('foci need a service URL', () {
    expect(LivekitFocus.fromJson({'type': 'livekit'}), isNull);
    expect(LivekitFocus.fromJson({'type': 'mesh'}), isNull);
    expect(
      LivekitFocus.fromJson({
        'type': 'livekit',
        'livekit_service_url': 'https://x.example/jwt',
      })!.toJson('!r:x'),
      {
        'type': 'livekit',
        'livekit_service_url': 'https://x.example/jwt',
        'livekit_alias': '!r:x',
      },
    );
  });
}
