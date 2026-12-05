# Video calls (MatrixRTC)

dampchat's group calls use MatrixRTC the way Element Call does, so people in
Element Web, Element X and Element Call can be in the same call.

## How a call works

- **Who's in the call** is room state: one `org.matrix.msc3401.call.member`
  state event per device (MSC4143). Joining writes ours, leaving empties it.
  Code: `lib/calls/rtc_membership.dart`.
- **Media** goes through a LiveKit SFU. The homeserver says which one in
  `.well-known/matrix/client` under `org.matrix.msc4143.rtc_foci` (or the
  `/rtc/transports` endpoint). We prove who we are to its lk-jwt-service
  with a Matrix OpenID token (`POST <service>/sfu/get`) and get a LiveKit
  token back. Code: `lib/calls/rtc_backend.dart`.
- **Members on other homeservers** publish to their own server's SFU. We
  connect to each SFU someone publishes on (Element Call's "multi SFU").
- **Crash safety**: before writing our membership we schedule a delayed
  "left" event on the server (MSC4140) and keep pushing it back every 5
  seconds. If the app dies, the server sends it after 8 seconds.
- **Encryption** (encrypted rooms): each device makes a random media key and
  sends it to every other call device as an Olm-encrypted to-device message
  (`io.element.call.encryption_keys`). LiveKit encrypts frames with it. The
  key settings (HKDF, 256-slot key ring) match Element Call. When someone
  leaves, we make a new key. Code: `lib/calls/call_keys.dart`.
- **Reactions** are `io.element.call.reaction` room events pointing at the
  sender's membership event, shown on their tile for 3 seconds.
- **End call for everyone** (moderators only) empties every member's call
  state event. dampchat and Element clients leave when that happens.

## Who can join

The call member event needs permission to send it. Rooms created in
dampchat (and Element) set it to level 0, so everyone can call. In other
rooms, an admin can turn on **Room settings > Let everyone join calls**.

## Web

Encrypted calls in the browser need `web/e2ee.worker.dart.js`, built from
`tool/e2ee_worker.dart`. Rebuild it after upgrading `livekit_client` or
`dart_webrtc`:

```
dart compile js tool/e2ee_worker.dart -o web/e2ee.worker.dart.js -O4
```

## Homeservers without a call server

If the homeserver lists no call server, joining an existing call uses the
call's server; starting one fails. A build can set a fallback with
`--dart-define=LIVEKIT_SERVICE_URL=https://.../livekit/jwt` (see
`docs/releases.md`).
