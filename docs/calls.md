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
- **Screen sharing** publishes a LiveKit track with source `screen_share`
  (plus `screen_share_audio` when a browser shares sound), which is what
  Element Call does, so each side shows the other's screen as an extra
  tile. A new screen from someone else takes the big view unless you're
  already focused on someone. Code: `RoomCall.startScreenShare`.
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

## Screen sharing per platform

| Platform | How it picks what to share |
|---|---|
| Windows, Linux, macOS app | LiveKit's `ScreenSelectDialog` (screens and windows with thumbnails) |
| Desktop browsers | The browser's own picker; tab or system sound can be shared too |
| Android | The system consent dialog. A `mediaProjection` foreground service (`ScreenShareService.kt`) runs while sharing, as Android 14+ requires, and shows a "Sharing your screen" notification |
| iOS | Not yet: needs a broadcast upload extension target, an App Group and its own provisioning profile |
| Mobile browsers | Not possible (no screen capture API) |

## Around the call screen

- **Floating window** (`lib/calls/call_pip.dart`): `CallPip` sits above the
  root navigator in `MaterialApp.builder`; `CallRouteObserver` hides it while
  the call page (route name `call`) is the top non-popup route. It shows the
  focused tile, else the last remote speaker. Settings > Voice & video can
  turn it off.
- **Connection quality**: LiveKit's per-participant `connectionQuality`
  (measured by the SFU) as signal bars on each tile; `RoomReconnectingEvent`
  on our own SFU shows "Reconnecting…".
- **Ongoing call notification** (`lib/calls/call_notification.dart`, channel
  `dampchat/call_notification`):
  - Android: `CallService.kt`, a foreground service of type
    mediaPlayback|microphone|camera (only types whose permission is granted),
    `Notification.CallStyle.forOngoingCall` on Android 12+. Buttons come back
    as service intents and go to Dart as `action` calls (mute, unmute, leave);
    a tap opens `MainActivity` with `OPEN_CALL`.
  - iOS: `CallNotificationChannel` in `AppDelegate.swift` posts a passive
    notification when the app enters the background during a call and removes
    it on return. Categories `dampchat_call_live` / `dampchat_call_muted` are
    merged with flutter_local_notifications' own.
- **Device settings** (`lib/calls/call_prefs.dart`, per device in
  SharedPreferences `calls.*`): camera/mic/speaker device ids, speakerphone
  default (phones, via `AudioManager.setSpeakerOutputPreferred`), and audio
  processing switches, used for every call's capture options. The mic test in
  Settings sends the microphone over a local WebRTC loopback, reads
  `audioLevel` from its stats and can play the far end back.
