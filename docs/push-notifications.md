# Notifications and push

## What works today

| Platform | App open / running | App closed |
| --- | --- | --- |
| Android | Local notifications from sync | **Firebase** (needs Sygnal) or **UnifiedPush** (ntfy, Sunup…), user's choice |
| Windows | Toast notifications from sync | Not yet (no remote push on Windows) |
| Web | Browser notifications while the tab is open | Not yet (needs Web Push, see below) |
| iOS | Local notifications from sync | Firebase + APNs (app side done; needs the Apple steps below) |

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

Already in the repo:
- `ios/Runner/Runner.entitlements` with `aps-environment` (the Push
  Notifications capability), set as the Runner target's entitlements.
- Background modes `remote-notification` and `fetch` in `Info.plist`.
- A **Copy Firebase config** build phase that copies
  `ios/Runner/GoogleService-Info.plist` into the app when the file exists.
  The plist is gitignored like `google-services.json`; without it the app
  still builds and push is just off.
- `AppDelegate.swift` sets the notification center delegate and registers
  for remote notifications at launch. The Dart side asks for permission,
  waits for the APNs token, gets the FCM token and registers a pusher with
  app id `com.dampchat.dampchat.ios` (Sygnal config has it).
- Settings › Notifications › Background push shows Firebase only on iOS
  (no UnifiedPush choice).

Without a Mac: GitHub Actions builds the signed app and uploads it to
TestFlight. See `docs/releases.md` > iOS for the secrets; the APNs key
upload to Firebase (step 2 below) is still needed.

With a Mac and the Apple Developer account:
1. developer.apple.com › Certificates, IDs & Profiles › Keys: create a key
   with **Apple Push Notifications service (APNs)**, download the `.p8`, note
   its Key ID and your Team ID.
2. Firebase console › Project settings › Cloud Messaging › Apple app
   configuration (iOS app `com.dampchat.dampchat`): upload the `.p8` with
   the Key ID and Team ID.
3. Identifiers › `com.dampchat.dampchat`: make sure Push Notifications is
   enabled (Xcode's automatic signing does this when the entitlement is
   present).
4. Open `ios/Runner.xcworkspace` in Xcode, Runner › Signing & Capabilities:
   pick your team. Push Notifications and Background Modes should already
   show up.
5. Run on a real iPhone (the simulator gets no APNs token):

        flutter run --release --dart-define=PUSH_GATEWAY_URL=https://<your-host>/_matrix/push/v1/notify

   Allow notifications, check Settings › Notifications › Background push
   says "On, via Firebase", then lock the phone and send a message from
   another account.

Limits: iOS delivers these as background pushes and may throttle them, and
it doesn't wake an app the user force-quit from the app switcher. The
reliable fix is a Notification Service Extension that decrypts before
display (follow-up).

## Other platforms

- **Web:** a VAPID key pair and a gateway that speaks Web Push (Sygnal has a
  `webpush` pushkin), plus a service worker that handles `push` events.
- **Windows:** no practical Matrix remote push; the usual approach is to keep
  the app running in the system tray so sync keeps delivering. Note that
  `firebase_core` downloads the Firebase C++ SDK the first time the Windows
  app is built (not used at runtime on Windows).
