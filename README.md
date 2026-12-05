# dampchat

A Matrix chat client built with Flutter for Android, iOS, Windows and web.
This is the starter version: sign in, see your rooms, read and send
end-to-end encrypted messages.

## What works today

- **Sign in** with password on any homeserver, using a username, a full
  Matrix ID (`@you:server`) or an email address linked to the account.
  The session is restored on the next launch.
- **End-to-end encryption** through the Matrix Dart SDK and vodozemac.
  Every new direct chat and room is created encrypted, and an unencrypted
  room can be switched to encrypted from its menu. Messages that can't be
  decrypted yet are shown as such.
- **Room list** of joined rooms and invites, with unread counts, a lock icon
  for encrypted rooms and an icon for spaces.
- **Room view** with the timeline, older history loading on scroll, sending
  text, accepting or declining invites, and leaving the room.
- **New chat** button: a user ID starts a DM, `#alias` or `!id` joins a room,
  anything else creates a new encrypted room.

Tested on 2026-12-03 with a web build against a local Synapse: two users
exchanged messages in an encrypted DM, both saw each other's text, and the
server only stored `m.room.encrypted` events.

## Not done yet

These are on the requirements list and the code is laid out for them, but
they are not built: cross-signing, device verification UI and key backup
(so a second device can read old messages), spaces browser and join/leave
for spaces, custom emotes (MSC2545 image packs), search, push notifications,
video calls, threads, attachments, replies, reactions and edits.

## Layout

```
lib/
  main.dart                 starts the client and the app
  app.dart                  switches between login and the room list
  matrix/client_setup.dart  vodozemac, database and Client configuration
  pages/login_page.dart
  pages/room_list_page.dart
  pages/room_page.dart
  widgets/message_input.dart
web/pkg/                    vodozemac wasm for the web build
```

## Running

Needs Flutter 3.50 or newer (built with 3.50.1, Dart 3.14).

```sh
flutter pub get
flutter run -d chrome      # or android, ios, windows
```

Platform notes:

- **Android / iOS**: the native vodozemac library is built from Rust by
  `flutter_vodozemac` (iOS with CocoaPods) or downloaded prebuilt (iOS with
  Swift Package Manager). A Rust toolchain may be needed the first time.
- **Windows**: the SDK database uses `sqflite_common_ffi`. Not yet built on
  a Windows machine.
- **Web**: the database is IndexedDB. The vodozemac wasm in `web/pkg/` must
  match the `vodozemac` version in `pubspec.lock`. To refresh it:

  ```sh
  version=0.10.0
  curl -fsSLO "https://github.com/famedly/dart-vodozemac/releases/download/v${version}/vodozemac-web.zip"
  rm -rf web/pkg && unzip -q vodozemac-web.zip -d web/pkg && rm vodozemac-web.zip
  ```

## Release builds

**Actions > Release builds > Run workflow** builds Android, Windows, Linux
and iOS (unsigned) and publishes them on the Releases page. Keys come from
the "Release" environment's secrets; see
[docs/releases.md](docs/releases.md) for setup.

## License note

The Matrix Dart SDK (`matrix` package) is AGPL-3.0.
