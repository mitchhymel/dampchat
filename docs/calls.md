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
  leaves, we make a new key, send it, and two seconds later switch our
  senders to it (`E2EEManager.setKeyIndex`: livekit_client, unlike
  livekit-js, leaves existing encryptors on their first key). A member
  whose membership `created_ts` changes (left and rejoined on the same
  device between syncs) gets our key again, as in Element Call.
  Code: `lib/calls/call_keys.dart`.
- **Key recovery**: the key provider reports a track that fails to decrypt
  10 times (`failureTolerance: 10`) or has no key. If a remote member's
  media stays like that for 3 s, `CallKeys.recover` hands their stored keys
  to LiveKit again and sends them a `com.dampchat.call.key_request`
  to-device message (encrypted); dampchat devices answer with their current
  key. At most every 10 s per member. Element Call ignores the request.
  Before this (1.22.5), someone who rejoined could stay deaf to members
  who had rotated their key, until everyone restarted the call.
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
| iOS | iOS's own Screen Broadcast sheet, with dampchat's extension picked. See below |
| Mobile browsers | Not possible (no screen capture API) |

### iOS

iOS only lets an app capture the whole screen (other apps too) through a
ReplayKit **broadcast upload extension**, which iOS runs as its own
process while the broadcast lasts:

- `ios/BroadcastExtension` (bundle `com.dampchat.dampchat.BroadcastExtension`)
  gets the screen's frames from ReplayKit and writes them as JPEGs to a
  Unix socket `rtc_SSFD` in the App Group `group.com.dampchat.dampchat`'s
  shared folder. It's LiveKit's Flutter example extension, plus stopping
  when the app asks and giving up after ~10 s when no call is listening
  (a broadcast started from Control Center outside a call).
- `Runner/Info.plist` names the group (`RTCAppGroupIdentifier`) and the
  extension (`RTCScreenSharingExtension`). flutter_webrtc's
  `FlutterBroadcastScreenCapturer` listens on the socket when a screen
  track is created with `useiOSBroadcastExtension: true` (device id
  `broadcast-manual`, so it doesn't show its own picker).
- Share screen calls livekit_client's `BroadcastManager.requestActivation`,
  which shows `RPSystemBroadcastPickerView`. When the person taps Start
  Broadcast, the extension posts the Darwin notification
  `iOS_BroadcastStarted`, and `RoomCall._onBroadcastChanged` publishes the
  track on our own SFU only (`shouldPublishTrack` is off, or livekit would
  publish it in every SFU room we receive from). Stop sharing unpublishes
  and posts `iOS_BroadcastRequestStop`; the extension ends the broadcast.
  Stopping from the red status bar posts `iOS_BroadcastStopped`, which
  unpublishes.
- The call keeps running in the background through the `audio` background
  mode, so sharing other apps works.
- Builds without the extension (unsigned/sideloaded, or TestFlight builds
  without `IOS_BROADCAST_PROVISIONING_PROFILE_BASE64`) hide the button:
  `ScreenShareChannel` in `AppDelegate.swift` reports whether the extension
  and the App Group are there (`ScreenShareService.iosAvailable`).
- Signing: see [releases.md › 4c](releases.md#4c-screen-sharing-app-group-extension-app-id-and-profile).

## Around the call screen

- **Floating window** (`lib/calls/call_pip.dart`): `CallPip` sits above the
  root navigator in `MaterialApp.builder`; `CallRouteObserver` hides it while
  the call page (route name `call`) is the top non-popup route. It shows the
  focused tile, else the last remote speaker. Settings > Voice & video can
  turn it off.
- **Connection quality** (`lib/calls/call_connection.dart`): LiveKit's
  per-participant `connectionQuality` (measured by the SFU) as signal bars on
  each tile; `RoomReconnectingEvent` on our own SFU shows "Reconnecting…".
  The SFU only tells a client about itself and the participants it is
  subscribed to, and only when the rating changes, so others' bars were
  often missing. Now every 3 s `RoomCall` measures its own connection from
  WebRTC stats (candidate-pair RTT, `remote-inbound-rtp` fractionLost,
  inbound loss/jitter, bitrates) and every 6 s publishes it as a lossy
  LiveKit data message, topic `com.dampchat.call.connection` (JSON: `v`,
  `quality`, `rtt_ms`, `up_loss`, `down_loss`, `jitter_ms`, `up_kbps`,
  `down_kbps`); reports older than 15 s are dropped. It also measures each
  remote participant's tracks as received here, which works for Element
  Call users too. A tile's bars use the SFU rating, else the shared one,
  else a verdict from the received stats. Tapping the bars shows the numbers.
- **Raised hands** (Element Call compatible): an `m.reaction` with key `🖐️`
  (`m.annotation`) on the member's call membership event; lowering redacts
  it. Order is the reaction's `origin_server_ts`. Hands raised before we
  joined are found with `/relations/{membership}/m.annotation` (decrypted in
  encrypted rooms). A new membership event (rejoin) drops the hand, as in
  Element Call; leaving redacts our own. Moderators (redact power) can lower
  anyone's hand.
- **Settings in the call**: the gear button opens `CallSettings(inCallSheet:
  true)`. `RoomCall` listens to `CallPrefs` while connected: a mic or
  processing change runs `restartTrack` with new `AudioCaptureOptions`, a
  camera change `restartTrack` with new `CameraCaptureOptions` (muted tracks
  pick it up when turned back on), speakers via `CallPrefs.applyOutput`.
  Turning the mic or camera on for the first time creates the track from
  the current settings rather than the room's defaults.
- **Docked call** (`lib/calls/call_dock.dart`): in windows at least `LayoutPrefs.panelsMinWidth` wide (default 900 px,
  Settings › Appearance › Layout) the call
  screen's "Move to side panel" sets `CallDock.docked` and pops the call
  page; `HomePage` shows `CallDock` (380 px, `CallView(compact: true)`) as
  its own column right of any other panel. Opening the call page undocks.
  The floating window hides while a dock is on screen and the home page is
  the top route (`CallRouteObserver.atHome`).
- **Chat beside the full-screen call**: at >= 800 px the call page's chat
  button shows a 400 px `RoomView` of the call's room right of the call.
  `openCall` does nothing when the call page is already showing, so the
  room's "Return" banner there doesn't stack another call page.
- **Reaction sounds** (`assets/sounds/call/`, from Element Call, credits in
  `assets/sounds/CREDITS.md`): `reactionSoundFor` maps a reaction to Element
  Call's sound (others play `generic`); someone else raising a hand plays
  `raise_hand`. Played with the notification `SoundPlayer` at
  `CallPrefs.reactionVolume` (slider under the switch, also in the in-call
  sheet; letting go plays `generic` as a sample); off with
  `CallPrefs.reactionSounds` (Settings > Voice & video).
- **Speaking highlight** (`lib/calls/call_audio_levels.dart`): LiveKit's
  `isSpeaking` comes from the SFU's active-speaker detection, which needs a
  voice to stay above about -35 dBov for a while, so soft talking and short
  noises never lit a tile. `RoomCall._measureLevels` polls WebRTC stats
  every 200 ms (our mic sender's `media-source`, each remote audio
  receiver's `inbound-rtp`), takes the level from the `totalAudioEnergy` /
  `totalSamplesDuration` deltas (or `audioLevel`), and marks anyone above
  0.003 (about -50 dBFS, above codec comfort noise) as `heard` for 600 ms.
  `CallTile.speaking` is `heard` or the server's `isSpeaking`.
- **Pre-join settings**: the gear on `CallPrejoinPage` opens the same sheet;
  the preview restarts when `CallPrefs.cameraId` changes.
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

## Headset mute buttons

`lib/calls/platform/headset_mute.dart` (channel `dampchat/headset_mute`)
starts a native watcher once a call is connected and Settings > Voice &
video > Headset mute button is on. Headsets don't send one standard mute
signal, so each platform listens where its system reports one, and keeps
that system mute equal to the call's mute both ways so the next press
always flips the call. The system mute is put back when the call ends.

- Windows (`windows/runner/headset_mute.cpp`): the mute switch
  (IAudioEndpointVolume) of the capture endpoints this process has an
  audio session on, falling back to the default microphones. Bluetooth
  hands-free headsets report their mute button with AT+VGM and USB headsets
  through their audio control, and Windows turns both into that switch.
  Devices connecting mid-call are picked up (IMMNotificationClient).
- Android (`HeadsetMute.kt`): the system microphone mute
  (ACTION_MICROPHONE_MUTE_CHANGED; the system flips it for KEYCODE_MUTE),
  plus a media session during the call that turns hook / play-pause
  buttons into a mute toggle. WebRTC's audio routing unmutes the system
  microphone as it starts, so changes in the first 1.5 s are undone, not
  passed on.
- iOS 17+ (`HeadsetMuteChannel` in `AppDelegate.swift`): AVAudioApplication
  input mute, which AirPods and Beats mute gestures flip.

Each headset press is written to the diagnostic log ("[Call] Headset ...")
with where it came from, which helps when a headset does nothing.

