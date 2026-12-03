# Notifications and push

## What works today

| Platform | App open / running | App closed |
| --- | --- | --- |
| Android | Local notifications from sync | **UnifiedPush** (ntfy) or **Firebase** (needs Sygnal) |
| Windows | Toast notifications from sync | Not yet (no remote push on Windows) |
| Web | Browser notifications while the tab is open | Not yet (needs Web Push, see below) |
| iOS | Local notifications from sync | Firebase + APNs once the Apple side is set up (see below) |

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

## Trying UnifiedPush on Android

1. Install **ntfy** from the Play Store or F-Droid and open it once.
2. Open dampchat › Settings › Notifications › Background push and pick ntfy.
3. dampchat registers a pusher on your homeserver that points at ntfy's Matrix
   gateway (`https://ntfy.sh/_matrix/push/v1/notify`), or at
   `https://matrix.gateway.unifiedpush.org` for distributors that aren't
   Matrix gateways themselves.

No Google/Firebase account is involved.

## Firebase push (Android without ntfy, and iOS)

The app side is built: `lib/notifications/push/fcm_push.dart`. It turns on
only when the build has both a Firebase config and a push gateway URL, so
builds without them behave exactly as before. On Android, an installed
UnifiedPush distributor (ntfy) is preferred and Firebase is the fallback;
Settings › Notifications › Background push lets you pick.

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

### 4. iOS (later, needs the Apple Developer account)
- In Apple Developer: an APNs auth key (.p8). Upload it in Firebase ›
  Project settings › Cloud Messaging › Apple app configuration.
- Add an iOS app `com.dampchat.dampchat` in Firebase and put its
  `GoogleService-Info.plist` in `ios/Runner/` (added to the Runner target).
- In Xcode, add the Push Notifications capability. Background modes
  (`remote-notification`) are already in Info.plist.
- Until then the iOS build has no Firebase config, so push is simply off
  there (the "temporary config").
- Follow-up for reliable E2EE notifications on iOS: a Notification Service
  Extension that decrypts before display (iOS throttles background data
  pushes).

## Other platforms

- **Web:** a VAPID key pair and a gateway that speaks Web Push (Sygnal has a
  `webpush` pushkin), plus a service worker that handles `push` events.
- **Windows:** no practical Matrix remote push; the usual approach is to keep
  the app running in the system tray so sync keeps delivering. Note that
  `firebase_core` downloads the Firebase C++ SDK the first time the Windows
  app is built (not used at runtime on Windows).
