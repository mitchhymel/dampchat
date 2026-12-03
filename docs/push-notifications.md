# Notifications and push

## What works today

| Platform | App open / running | App closed |
| --- | --- | --- |
| Android | Local notifications from sync | **UnifiedPush** (needs a distributor app, e.g. ntfy) |
| Windows | Toast notifications from sync | Not yet (no remote push on Windows) |
| Web | Browser notifications while the tab is open | Not yet (needs Web Push, see below) |
| iOS | Local notifications from sync | Not yet (needs APNs + a push gateway, see below) |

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

## What remote push on other platforms needs (owner setup)

These need accounts only the project owner can create:

- **iOS (and Android without a distributor app):** Apple Developer account
  with an APNs key, a Firebase project (FCM), and a Matrix push gateway
  (Sygnal) deployed somewhere reachable, configured with the APNs key and FCM
  service account. The app would then add `firebase_messaging`, register an
  `http` pusher with the gateway URL and `app_id` matching the Sygnal config,
  and on iOS use a Notification Service Extension to decrypt before display.
- **Web:** a VAPID key pair and a gateway that speaks Web Push (Sygnal has a
  `webpush` pushkin), plus a service worker that handles `push` events.
- **Windows:** no practical Matrix remote push; the usual approach is to keep
  the app running in the system tray so sync keeps delivering.
