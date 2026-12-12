# Notifications and push

## What works today

| Platform | App open / running | App closed |
| --- | --- | --- |
| Android | Local notifications from sync | **Firebase** (needs Sygnal) or **UnifiedPush** (ntfy, Sunup…), user's choice |
| Windows | Toast notifications from sync | Not yet (no remote push on Windows) |
| Web | Browser notifications while the tab is open | Not yet (needs Web Push, see below) |
| iOS | Local notifications from sync | APNs through Sygnal + a notification extension (TestFlight builds; see below) |

Notifications are decided by the account's **Matrix push rules**, which
Settings › Notifications edits (they're shared with Element, FluffyChat etc.).
Device-only settings (show on this device, show message text) are stored
locally.

### End-to-end encryption

Pushers are registered with `format: event_id_only`, so the push gateway and
distributor only ever see a room id and an event id. When a push arrives the
app fetches the event, decrypts it on the device
(`Client.getEventByPushNotification`) and re-checks the push rules against the
decrypted content (so "mentions only" rooms and keywords work in encrypted
rooms).

Limitation of Matrix itself: the homeserver can't read encrypted messages, so
it pushes every encrypted group message when "Group messages" is on, and none
when it's off. Mentions/keywords in encrypted rooms therefore only notify
while "Group messages" is on.

## Choosing a push provider on Android

Settings › Notifications › Background push offers:

- **Firebase (Google)**: through Google Play services and our Sygnal gateway.
  Only offered when the build has Firebase and `PUSH_GATEWAY_URL`.
- **UnifiedPush**: through a distributor app. **ntfy** (Play Store, F-Droid)
  and **Sunup** (F-Droid; uses Mozilla's push server, open it once after
  installing) are always listed, with install links when missing; any other
  installed distributor is listed too.

The choice is stored on the device (`notifications.pushProvider`). Before
the user picks, an installed distributor wins and Firebase is the fallback.
Switching unregisters from the old provider and **deletes the old Matrix
pusher** (the app id and pushkey of the current pusher are stored, see
`lib/notifications/push/pushers.dart`), so the homeserver never pushes to
two places.

Gateways: ntfy is a Matrix gateway itself
(`https://ntfy.sh/_matrix/push/v1/notify`, found by discovery). Sunup's
Mozilla server isn't, so its pushes go through
`https://matrix.gateway.unifiedpush.org`. No Google account is involved
with UnifiedPush.

## Firebase push (Android and iOS)

The app side is built: `lib/notifications/push/fcm_push.dart`. It turns on
only when the build has both a Firebase config and a push gateway URL, so
builds without them behave exactly as before. On Android it's one of the
two choices in Settings › Notifications › Background push (see above).

How a push travels: homeserver → **Sygnal** (holds the Firebase key) →
Firebase → phone → dampchat fetches and decrypts the message. Only a room id
and event id pass through Sygnal and Google/Apple.

### 1. Firebase project (done by the owner)
- Android app with package `com.dampchat.dampchat`; save its
  `google-services.json` as `android/app/google-services.json`. Gradle only
  applies the Google Services plugin when this file exists.
- Project settings › Service accounts › Generate new private key. This JSON
  is a secret: keep it out of the repo; it only goes on the Sygnal server.

### 2. Run Sygnal on Cloud Run (same Google Cloud project as Firebase)
`deploy/sygnal/deploy-cloud-run.ps1` does it all: enables Cloud Run and
Secret Manager, stores the service account key and `sygnal.yaml` as secrets,
and deploys the official `matrixdotorg/sygnal` image with them mounted as
files. Needs `gcloud` signed in and billing (Blaze plan) on the project.

    cd deploy\sygnal
    .\deploy-cloud-run.ps1 -ProjectId <firebase-project-id> -KeyFile <path-to-key.json>

It prints the gateway URL (`https://sygnal-…run.app/_matrix/push/v1/notify`).
Any other always-on HTTPS host works too with the same `sygnal.yaml`.

### 3. Build the app with the gateway URL

    flutter run --dart-define=PUSH_GATEWAY_URL=https://<your-host>/_matrix/push/v1/notify

### 4. iOS

iOS doesn't go through Firebase for the push itself (Firebase only hands
the app its APNs token): Sygnal sends straight to Apple, app id
`com.dampchat.dampchat.ios.apns`. How a push travels: homeserver → Sygnal
(holds the APNs `.p8` key) → APNs → the **notification service extension**
(`ios/NotificationService`) → notification.

Why: iOS only reliably shows a push that carries a visible alert. Waking
the app in the background to decrypt and show it (what Android does) is
throttled by iOS and never happens after the app was swiped away. So every
message push is an alert with `mutable-content` (set by the pusher's
`default_payload`, `lib/notifications/push/pushers.dart`); iOS runs the
extension first, which fetches the event from the homeserver and writes
room, sender and text. Pushes that only update the badge (a room was read
somewhere) carry no alert, so they stay silent; Firebase can't do that,
which is why iOS uses Sygnal's APNs pushkin.

- Encrypted messages: the extension can't run the Dart SDK, but it
  decrypts Megolm itself (`ios/NotificationService/Megolm.swift`: hash
  ratchet, HKDF, AES-CBC, MAC and Ed25519 check with CryptoKit and
  CommonCrypto). While "Show message text" is on, the app shares each room
  key (inbound Megolm session, as a key export) it learns of, from to-device
  room keys, every encrypted message it sees, and on start each encrypted
  room's latest message (`lib/notifications/push/ios_room_keys.dart`).
  They go into the shared keychain group, one item per room with its
  newest 30 sessions, readable after first unlock, never synced
  (`ios/Shared/RoomKeys.swift`). Turning the setting off, turning push off
  or signing out deletes them. The extension only reads keys, so it never
  disturbs the app's own sessions.
- What still says "Encrypted message": a message in a session the sender
  started while dampchat wasn't running (the key arrives as an Olm
  to-device message only the app can read). Senders usually rotate every
  100 messages or week, or when the room's members change. When the app
  opens, its own decrypted notification for the room replaces the push
  one, and reading the room clears both.
- `tool/ios/megolm_test/run.sh` checks `Megolm.swift` against vodozemac on
  Linux (Docker `swift` image); see the script.
- The app gives the extension the homeserver, access token and the "Show
  message content" setting through a shared keychain group
  (`ios/Shared/PushCredentials.swift`, `keychain-access-groups` in both
  entitlements files), updated at every start and resume.
- Taps open the room (`AppDelegate.swift`, channel `dampchat/push`).
- Encrypted rooms on "mentions only": the server can't see mentions in
  encrypted messages, so with "Group messages" on, iOS shows every
  encrypted message there (Android re-checks after decrypting).

Already in the repo:
- `ios/Runner/Runner.entitlements` with `aps-environment` (the Push
  Notifications capability), set as the Runner target's entitlements.
- The `NotificationService` extension target, embedded in the app.
- A **Copy Firebase config** build phase that copies
  `ios/Runner/GoogleService-Info.plist` into the app when the file exists.
  The plist is gitignored like `google-services.json`; without it the app
  still builds and push is just off.
- Settings › Notifications › Background push shows Firebase only on iOS
  (no UnifiedPush choice).

Owner setup (once, no Mac needed):
1. developer.apple.com › Certificates, IDs & Profiles › Keys: a key with
   **Apple Push Notifications service (APNs)**. Keep the `.p8` (Apple
   lets you download it once), its Key ID and your Team ID. The key
   already uploaded to Firebase works.
2. Deploy Sygnal with it (adds the `com.dampchat.dampchat.ios.apns` app;
   the old Firebase iOS app stays for installs that haven't updated):

        cd deploy\sygnal
        .\deploy-cloud-run.ps1 -ProjectId <firebase-project-id> -KeyFile <path-to-key.json> -ApnsKeyFile <path-to-AuthKey.p8> -ApnsKeyId <key id> -TeamId <team id>

3. The extension's App ID and provisioning profile for CI:
   `docs/releases.md` › iOS › 4b (`IOS_NSE_PROVISIONING_PROFILE_BASE64`).
4. Build with **iOS TestFlight build** and install from TestFlight. Open
   dampchat once after updating (that registers the new pusher and gives
   the extension its credentials), then lock the phone and send a message
   from another account.

Sygnal's APNs app uses `platform: production`, which is what TestFlight
and App Store builds use. Builds run from Xcode use the sandbox and won't
get pushes from it.

## Other platforms

- **Web:** a VAPID key pair and a gateway that speaks Web Push (Sygnal has a
  `webpush` pushkin), plus a service worker that handles `push` events.
- **Windows:** no practical Matrix remote push; the usual approach is to keep
  the app running in the system tray so sync keeps delivering. Note that
  `firebase_core` downloads the Firebase C++ SDK the first time the Windows
  app is built (not used at runtime on Windows).
