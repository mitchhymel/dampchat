# Release builds (GitHub Actions)

`.github/workflows/release.yml` builds release versions of the app and
publishes them on the repo's
[Releases page](https://github.com/mitchhymel/dampchat/releases):

| File | Platform |
|---|---|
| `dampchat-<tag>-android.apk` | Android (one APK for all phones) |
| `dampchat-<tag>-windows-x64.zip` | Windows 10/11, unzip and run `dampchat.exe` |
| `dampchat-<tag>-linux-x64.tar.gz` | Linux x64, unpack and run `./dampchat` |
| `dampchat-<tag>-ios-unsigned.ipa` | iOS, unsigned (see [iOS](#ios)) |

The tag is `v<version>-build.<run number>`, for example `v1.0.0-build.12`.
The version comes from `version:` in `pubspec.yaml`, and the run number is
used as the build number, so Android version codes always go up.

It only runs when you start it, to save Actions minutes: go to
**Actions > Release builds > Run workflow**, pick `main`, and press
**Run workflow**. If one platform fails, the release still goes out with the others, and its
notes list which platforms built.

No keys live in the repo. The workflow reads them from the **Release**
environment's **secrets** (hidden, for keys) and **variables** (visible, for
plain settings). Every one
is optional: without it the build still works, with that feature off.

| Name | Kind | What it's for | Without it |
|---|---|---|---|
| `KLIPY_API_KEY` | Secret | GIF search in the composer | GIF search is turned off |
| `PUSH_GATEWAY_URL` | Variable | Sygnal push gateway URL | No remote push (Firebase) |
| `LIVEKIT_SERVICE_URL` | Variable | Fallback call server (lk-jwt-service URL) for homeservers that advertise none | Calls only work on homeservers that list a call server in `.well-known` (matrix.org does) |
| `GOOGLE_SERVICES_JSON_BASE64` | Secret | `android/app/google-services.json` | Android has no Firebase push |
| `GOOGLE_SERVICE_INFO_PLIST_BASE64` | Secret | `ios/Runner/GoogleService-Info.plist` | iOS has no Firebase push |
| `ANDROID_KEYSTORE_BASE64` | Secret | Android release signing key | APK signed with a throwaway key (see below) |
| `ANDROID_KEYSTORE_PASSWORD` | Secret | Password of that keystore | |
| `ANDROID_KEY_ALIAS` | Secret | Key alias inside the keystore | |
| `ANDROID_KEY_PASSWORD` | Secret | Key password (if different from the keystore's) | Keystore password is used |

## Adding the secrets, step by step

All of this is on GitHub in the browser, plus a few commands in PowerShell on
your PC.

### 1. Open the settings page

1. Go to <https://github.com/mitchhymel/dampchat/settings/environments>
   (repo **Settings > Environments**) and open **Release** (create it with
   **New environment** if it isn't there; the name must be exactly
   `Release`).
2. The page has an **Environment secrets** section and an **Environment
   variables** section. Secrets are hidden once saved (you can replace them
   but not read them back). Variables are visible.

To add a secret: under **Environment secrets** press **Add environment
secret**, type the **Name** exactly as written below, paste the value, and
save. Variables work the same way under **Environment variables**.

Repository-level secrets (Settings > Secrets and variables > Actions) also
work, but keeping them in the environment means only this workflow's build
jobs can read them.

### 2. GIF search key

Add a **secret** named `KLIPY_API_KEY` with your KLIPY API key as the value.

### 3. Push gateway URL

Under **Environment variables**, add a **variable** named `PUSH_GATEWAY_URL` with
the value:

```
https://sygnal-981468551757.us-west1.run.app/_matrix/push/v1/notify
```

### 4. Firebase config files

GitHub secrets hold text, so the two Firebase files are stored as base64.
In PowerShell, from your local checkout (`E:\Dev\claudeProjects\dampchat`):

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\android\app\google-services.json")) | Set-Clipboard
```

That copies the encoded file to the clipboard. Add a **secret** named
`GOOGLE_SERVICES_JSON_BASE64` and paste it as the value.

For iOS, once you have `GoogleService-Info.plist`:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\ios\Runner\GoogleService-Info.plist")) | Set-Clipboard
```

Add it as a **secret** named `GOOGLE_SERVICE_INFO_PLIST_BASE64`.

### 5. Android signing key

Android only installs an update over an existing app if both are signed with
the same key. Make one release key now and keep it forever. If you lose it,
nobody can update the app in place again (and Google Play won't accept a
different key for the same app).

1. Create the keystore **outside the repo**. `keytool` ships with Android
   Studio:

   ```powershell
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v `
     -keystore "E:\Dev\claudeProjects\dampchat-upload-keystore.jks" `
     -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

   It asks for a password (remember it) and a name; the other questions can
   be left blank. With the PKCS12 type the key password is the same as the
   keystore password.
2. Back up the `.jks` file and its password somewhere safe, like a password
   manager.
3. Copy the keystore as base64:

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes("E:\Dev\claudeProjects\dampchat-upload-keystore.jks")) | Set-Clipboard
   ```

4. Add these **secrets**:
   - `ANDROID_KEYSTORE_BASE64`: paste the clipboard.
   - `ANDROID_KEYSTORE_PASSWORD`: the password you chose.
   - `ANDROID_KEY_ALIAS`: `upload`
   - `ANDROID_KEY_PASSWORD`: only needed if you set a different key password.

Without these secrets, the workflow signs the APK with a fresh debug key on
each run, so every release has to be uninstalled before the next one can be
installed.

**Switching from your current install:** the app you run today from Android
Studio or `flutter run` is signed with your PC's debug key. The first release
APK has a different key, so uninstall the old app once before installing it
(you will need to sign in again and verify the session).

To build a release-signed APK locally too, create `android/key.properties`
(gitignored) with:

```properties
storeFile=E:/Dev/claudeProjects/dampchat-upload-keystore.jks
storePassword=<password>
keyAlias=upload
keyPassword=<password>
```

### 6. Check it worked

Go to **Actions > Release builds > Run workflow** (on `main`), wait for it to
finish (about 15 to 25 minutes), then open **Releases**. The run's summary
page shows a yellow warning for each secret that was missing.

## iOS

Until the Apple Developer account is ready, the iOS build is unsigned
(`flutter build ios --no-codesign`, zipped into an `.ipa`). An unsigned
`.ipa` won't install as is. You can sign and install it with a tool like
Sideloadly or AltStore using a free Apple ID (apps expire after 7 days), or
build from a Mac with Xcode.

When the developer account is active, signed builds need these extra secrets
(the workflow will be updated to use them then):

| Name | What it is |
|---|---|
| `IOS_CERTIFICATE_P12_BASE64` | Apple Distribution certificate + private key exported from Keychain as `.p12`, base64 |
| `IOS_CERTIFICATE_PASSWORD` | Password chosen when exporting the `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | Ad Hoc (or App Store) provisioning profile for `com.dampchat.dampchat` with Push Notifications, base64 |
| `IOS_TEAM_ID` | 10-character Team ID from developer.apple.com > Membership |

## Installing the builds

- **Android:** download the `.apk` on the phone and open it. Android asks to
  allow installs from the browser the first time.
- **Windows:** unzip anywhere and run `dampchat.exe`. The app isn't
  code-signed, so SmartScreen may warn; choose **More info > Run anyway**.
- **Linux:** unpack and run `./dampchat`. Needs GTK 3 and WebKitGTK 4.1
  (`libgtk-3-0`, `libwebkit2gtk-4.1-0` on Debian/Ubuntu).

## Cost

The repo is private, so these runs use GitHub Actions minutes from your
account's monthly free allowance (2,000 minutes on GitHub Free). macOS
minutes count 10 times and Windows minutes 2 times, so one full release
uses roughly 150 to 250 of those minutes, mostly for iOS. That's why the
workflow only runs when started by hand. Check usage at
**GitHub Settings > Billing and licensing > Usage**. Public repos have no
limit.
