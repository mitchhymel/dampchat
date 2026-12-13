# Release builds (GitHub Actions)

There is one workflow per platform, plus two that build several platforms
and publish a GitHub Release. All of them only run when you start them (so
pull requests, including ones from forks, never run them or see the
secrets), except **TestFlight refresh**, which also runs once a day (see
[Keeping TestFlight from expiring](#keeping-testflight-from-expiring)). To
start one, go to **Actions**, pick the workflow on the left, press
**Run workflow**, pick `main`, and press **Run workflow** again.

| Workflow | File | What it does |
|---|---|---|
| **Release builds** | `release.yml` | Every platform below (iOS signed, uploaded to TestFlight, plus the unsigned `.ipa`), then publishes them on the [Releases page](https://github.com/mitchhymel/dampchat/releases) |
| **Release builds (Android, Windows, Linux)** | `release-desktop-android.yml` | Android, Windows and Linux only, published on the Releases page the same way. Doesn't bump the version (see [Versioning](#versioning)) and uses no macOS minutes |
| **Android build** | `build-android.yml` | Android APK only |
| **Windows build** | `build-windows.yml` | Windows installer and zip only |
| **Linux build** | `build-linux.yml` | Linux tar.gz only |
| **iOS unsigned build** | `build-ios-unsigned.yml` | Unsigned iOS `.ipa` only, to sign yourself. Doesn't touch TestFlight and needs no Apple secrets |
| **iOS TestFlight build** | `build-ios-testflight.yml` | Signed iOS `.ipa` with push, uploaded to TestFlight. Tick **Also build the unsigned .ipa** to get that one from the same run |
| **TestFlight refresh** | `testflight-refresh.yml` | Daily check of the newest TestFlight build's age; runs **iOS TestFlight build** on `main` when it is 80+ days old (see [Keeping TestFlight from expiring](#keeping-testflight-from-expiring)) |

A single-platform run doesn't publish a release. Its file is on the run's
summary page under **Artifacts** (a zip containing the file), kept for 90
days. The per-platform workflows are reusable workflows that **Release
builds** calls, so a fix to one platform's build is made in one place. Both
release workflows publish through `publish-release.yml`.

**Release builds** produces:

| File | Platform |
|---|---|
| `dampchat-<tag>-android.apk` | Android (one APK for all phones) |
| `dampchat-<tag>-windows-x64-setup.exe` | Windows 10/11 installer; updates itself (see [Windows installer and updates](#windows-installer-and-updates)) |
| `dampchat-<tag>-windows-x64.zip` | Windows 10/11 portable, unzip and run `dampchat.exe` (doesn't update itself) |
| `dampchat-<tag>-linux-x64.AppImage` | Linux x64, one file; updates itself (see [Linux AppImage and updates](#linux-appimage-and-updates)) |
| `dampchat-<tag>-linux-x64.tar.gz` | Linux x64, unpack and run `./dampchat` (doesn't update itself) |
| `dampchat-<tag>-ios.ipa` | iOS, signed for TestFlight, with push (see [iOS](#ios)) |
| `dampchat-<tag>-ios-unsigned.ipa` | iOS, unsigned, to sign yourself (no push) |

The tag is `v<version>-build.<build number>`, for example
`v1.1.0-build.488000`.

## Versioning

The version in `pubspec.yaml` is `MAJOR.MINOR.PATCH+build`, starting from
`1.0.0+0`.

- **Every pull request** bumps PATCH and leaves the `+build` part alone:
  `1.0.0+0` -> `1.0.1+0` -> `1.0.2+0`.
- **Release builds** bumps MINOR and resets PATCH (`1.0.2+0` -> `1.1.0+0`)
  with `tool/ci/bump_minor.sh`, commits that to `main` as "Release 1.1.0"
  (pushed by the workflow's own `GITHUB_TOKEN`), builds every platform from
  that commit and tags the release on it. The next PR then goes to `1.1.1+0`.
  Run from any branch other than `main`, it builds with the bumped version
  but commits nothing and publishes no release.
- Both release workflows push the release tag before the builds start, while
  the commit is still the tip of `main`; publishing then reuses that tag.
  Tagging at the end used to fail with `HTTP 403: Resource not accessible by
  integration` when a PR that changed `.github/workflows` merged during the
  builds, because `GITHUB_TOKEN` may not create a ref whose workflow files
  differ from `main`. If every platform fails, the tag is left without a
  release; delete it on GitHub if you like.
- The bump is committed before the builds start, so a run where every
  platform fails still uses up that minor version. Just run it again; the
  next one is `1.2.0`.
- **Release builds (Android, Windows, Linux)** doesn't bump or commit
  anything: it builds the version `pubspec.yaml` has, from the commit the
  run started on. Its tag still ends in the build number, so two runs on
  the same version (say `v1.1.6-build.488000` and `v1.1.6-build.488090`)
  are two separate releases and never collide. Like **Release builds**, it
  only publishes when run on `main`.
- The per-platform workflows don't bump anything: they build whatever
  version `pubspec.yaml` has.

The build number given to the stores is **not** the `+build` in
`pubspec.yaml`: CI replaces it with the number of minutes since 1 January
2026 (UTC) when the run started, worked out by `tool/ci/version.sh`. Android
version codes and TestFlight build numbers must keep going up, and earlier
builds already used numbers well above 0, so a `+0` build would be refused
as an update. The minutes count keeps going up across all the workflows,
so updates always install whichever workflow made the build. The app's
**Settings > App info** shows both, for example `1.1.0 (build 488000)`.

Going back from 1.22.0 to 1.0.0/1.1.0 is fine for Android (only the version
code has to go up) and for TestFlight while no version has been approved
for the App Store: Apple only refuses a version lower than one it has
**approved** for release (error ITMS-90062). Once a version is released on
the App Store, later uploads need a higher version than that one.

If one platform fails in **Release builds**, the release still goes out
with the others, and its notes list which platforms built. If iOS signing
or the TestFlight upload fails, the unsigned `.ipa` is still released.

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
work, but keeping them in the environment means only the build jobs can
read them.

### 2. GIF search key

Add a **secret** named `KLIPY_API_KEY` with your KLIPY API key as the value.

### 3. Push gateway URL

Under **Environment variables**, add a **variable** named `PUSH_GATEWAY_URL` with
your push gateway's URL, the one `deploy/sygnal/deploy-cloud-run.ps1` prints
(see [push-notifications.md](push-notifications.md)). It looks like:

```
https://sygnal-<number>.<region>.run.app/_matrix/push/v1/notify
```

### 4. Firebase config files

GitHub secrets hold text, so the two Firebase files are stored as base64.
In PowerShell, from the root of your local checkout:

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
     -keystore "C:\keys\dampchat-upload-keystore.jks" `
     -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

   It asks for a password (remember it) and a name; the other questions can
   be left blank. With the PKCS12 type the key password is the same as the
   keystore password.
2. Back up the `.jks` file and its password somewhere safe, like a password
   manager.
3. Copy the keystore as base64:

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\keys\dampchat-upload-keystore.jks")) | Set-Clipboard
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
storeFile=C:/keys/dampchat-upload-keystore.jks
storePassword=<password>
keyAlias=upload
keyPassword=<password>
```

### 6. Check it worked

Go to **Actions > Release builds > Run workflow** (on `main`), wait for it to
finish (about 15 to 25 minutes), then open **Releases**. The run's summary
page shows a yellow warning for each secret that was missing.

## iOS

**iOS TestFlight build** (and **Release builds**) builds a signed `.ipa`
with push notifications and uploads it to **TestFlight**, where you install
it on your iPhone with Apple's TestFlight app. It needs all the secrets
below and stops with an error if one is missing. **iOS unsigned build**
needs none of them (only `GOOGLE_SERVICE_INFO_PLIST_BASE64`, optional).
Every release also has the unsigned `.ipa` for people who sign it
themselves (Sideloadly, AltStore).
Push doesn't work in that one: a free Apple ID can't have the push
entitlement, and a build re-signed under someone else's team or bundle ID
can't receive dampchat's APNs pushes.

Everything below works from Windows: the Apple Developer site and App Store
Connect in the browser, and `openssl` from **Git Bash** (it comes with Git
for Windows). No Mac needed.

| Name | Kind | What it is |
|---|---|---|
| `IOS_TEAM_ID` | Secret | 10-character Team ID |
| `IOS_CERTIFICATE_P12_BASE64` | Secret | Apple Distribution certificate + private key as `.p12`, base64 |
| `IOS_CERTIFICATE_PASSWORD` | Secret | Password of that `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | Secret | App Store provisioning profile for `com.dampchat.dampchat`, base64 |
| `IOS_NSE_PROVISIONING_PROFILE_BASE64` | Secret | App Store provisioning profile for `com.dampchat.dampchat.NotificationService` (the notification extension), base64. Without it the extension is left out and iOS pushes only say "New message" |
| `IOS_BROADCAST_PROVISIONING_PROFILE_BASE64` | Secret | App Store provisioning profile for `com.dampchat.dampchat.BroadcastExtension` (screen sharing in calls), base64; needs the App Group `group.com.dampchat.dampchat`, which the app's profile must have too. Without it the extension is left out and iOS can't share the screen ([4c](#4c-screen-sharing-app-group-extension-app-id-and-profile)) |
| `IOS_SHARE_PROVISIONING_PROFILE_BASE64` | Secret | App Store provisioning profile for `com.dampchat.dampchat.ShareExtension` (dampchat in the share sheet), base64; needs the App Group `group.com.dampchat.dampchat`, like the broadcast one. Without it the extension is left out and dampchat isn't in the iOS share sheet ([4d](#4d-share-sheet-share-extension-app-id-and-profile)) |
| `APP_STORE_CONNECT_KEY_ID` | Secret | App Store Connect API key ID (for the TestFlight upload) |
| `APP_STORE_CONNECT_ISSUER_ID` | Secret | Issuer ID shown above the API keys list |
| `APP_STORE_CONNECT_KEY_BASE64` | Secret | That API key's `.p8` file, base64 |
| `GOOGLE_SERVICE_INFO_PLIST_BASE64` | Secret | Firebase iOS config (see step 4 above); needed for push |

The APNs key (`.p8`) is separate from all of these: it goes on the push
gateway (`deploy/sygnal/deploy-cloud-run.ps1 -ApnsKeyFile`, see
[push-notifications.md](push-notifications.md#4-ios)) and in Firebase.

### 1. Team ID

<https://developer.apple.com/account> > **Membership details** > **Team
ID**. Save it as the secret `IOS_TEAM_ID`.

### 2. App ID with Push Notifications

<https://developer.apple.com/account/resources/identifiers/list> > **+** >
**App IDs** > **App**. Description `dampchat`, **Explicit** Bundle ID
`com.dampchat.dampchat`, and tick **Push Notifications** in the
capabilities list. If the App ID already exists, open it, tick **Push
Notifications** and save.

### 3. Distribution certificate

In Git Bash, in a folder **outside** the repo (the private key is a
secret):

```bash
mkdir -p ~/dampchat-signing && cd ~/dampchat-signing
# MSYS_NO_PATHCONV stops Git Bash turning "/CN=..." into a Windows path.
MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes -keyout distribution.key \
  -out distribution.csr -subj "/CN=dampchat distribution/C=US"
```

Then <https://developer.apple.com/account/resources/certificates/list> >
**+** > **Apple Distribution** > upload `distribution.csr` > **Download**,
and save `distribution.cer` in the same folder. Turn it into a `.p12`
(pick a password; macOS needs these older encryption options):

```bash
openssl x509 -inform DER -in distribution.cer -out distribution.pem
openssl pkcs12 -export -inkey distribution.key -in distribution.pem \
  -out distribution.p12 -name "dampchat distribution" \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1
```

Save the password as `IOS_CERTIFICATE_PASSWORD`, and the file as
`IOS_CERTIFICATE_P12_BASE64` (copies it to the clipboard):

```bash
base64 -w0 distribution.p12 | clip
```

### 4. Provisioning profile

<https://developer.apple.com/account/resources/profiles/list> > **+** >
**App Store Connect** (under Distribution) > App ID `com.dampchat.dampchat`
> the certificate from step 3 > name it `dampchat App Store` > **Generate**
> **Download**. Then in Git Bash:

```bash
base64 -w0 ~/Downloads/dampchat_App_Store.mobileprovision | clip
```

Save it as `IOS_PROVISIONING_PROFILE_BASE64`. If you change the App ID's
capabilities later, edit and download the profile again (the build stops
with an error if the profile has no Push Notifications).

### 4b. Notification extension App ID and profile

iOS shows push notifications through a small extension inside the app
(`ios/NotificationService`), which needs its own App ID and profile.

1. <https://developer.apple.com/account/resources/identifiers/list> > **+**
   > **App IDs** > **App**. Description `dampchat notifications`,
   **Explicit** Bundle ID `com.dampchat.dampchat.NotificationService`. No
   capabilities needed > **Continue** > **Register**.
2. <https://developer.apple.com/account/resources/profiles/list> > **+** >
   **App Store Connect** > App ID `com.dampchat.dampchat.NotificationService`
   > the same certificate as step 3 > name it `dampchat NSE App Store` >
   **Generate** > **Download**. Then in Git Bash:

```bash
base64 -w0 ~/Downloads/dampchat_NSE_App_Store.mobileprovision | clip
```

Save it as `IOS_NSE_PROVISIONING_PROFILE_BASE64`. When you renew the
distribution certificate, regenerate this profile too.

### 4c. Screen sharing: App Group, extension App ID and profile

iOS lets an app share the whole screen only through a broadcast upload
extension (`ios/BroadcastExtension`), which needs its own App ID and
profile, plus an App Group that both it and the app belong to (they pass
the screen's frames through the group's shared folder). Without the secret
below, builds leave the extension out and the Share screen button is hidden
on iOS; everything else works.

1. <https://developer.apple.com/account/resources/identifiers/list/applicationGroup>
   > **+** > **App Groups**. Description `dampchat`, Identifier
   `group.com.dampchat.dampchat` > **Continue** > **Register**.
2. <https://developer.apple.com/account/resources/identifiers/list> > the
   App ID `com.dampchat.dampchat` > tick **App Groups** > **Configure** >
   tick `group.com.dampchat.dampchat` > **Continue** > **Save** (confirm the
   warning about profiles).
3. Same page > **+** > **App IDs** > **App**. Description
   `dampchat screen sharing`, **Explicit** Bundle ID
   `com.dampchat.dampchat.BroadcastExtension`, tick **App Groups** >
   **Continue** > **Register**. Open it again > **App Groups** >
   **Configure** > tick `group.com.dampchat.dampchat` > **Save**.
4. <https://developer.apple.com/account/resources/profiles/list> > `dampchat
   App Store` > **Edit** > **Save** > **Download** (step 2 made the old one
   invalid). Save it again as `IOS_PROVISIONING_PROFILE_BASE64`, as in
   step 4.
5. Profiles > **+** > **App Store Connect** > App ID
   `com.dampchat.dampchat.BroadcastExtension` > the same certificate as step
   3 > name it `dampchat Broadcast App Store` > **Generate** > **Download**.
   Then in Git Bash:

```bash
base64 -w0 ~/Downloads/dampchat_Broadcast_App_Store.mobileprovision | clip
```

Save it as `IOS_BROADCAST_PROVISIONING_PROFILE_BASE64`. The build stops
with an error if either profile is missing the App Group. When you renew
the distribution certificate, regenerate this profile too.

### 4d. Share sheet: Share Extension App ID and profile

dampchat shows up in other apps' share sheets through a Share Extension
(`ios/ShareExtension`). It copies what was shared into the App Group from
4c, steps 1 and 2 (do those first if you haven't), and opens dampchat,
which asks which chat to send it to. Without the secret below, builds
leave the extension out; everything else works.

1. <https://developer.apple.com/account/resources/identifiers/list> > **+**
   > **App IDs** > **App**. Description `dampchat share`, **Explicit**
   Bundle ID `com.dampchat.dampchat.ShareExtension`, tick **App Groups** >
   **Continue** > **Register**. Open it again > **App Groups** >
   **Configure** > tick `group.com.dampchat.dampchat` > **Save**.
2. <https://developer.apple.com/account/resources/profiles/list> > **+** >
   **App Store Connect** > App ID `com.dampchat.dampchat.ShareExtension` >
   the same certificate as step 3 > name it `dampchat Share App Store` >
   **Generate** > **Download**. Then in Git Bash:

```bash
base64 -w0 ~/Downloads/dampchat_Share_App_Store.mobileprovision | clip
```

Save it as `IOS_SHARE_PROVISIONING_PROFILE_BASE64`. The app's own profile
doesn't need regenerating if it already has the App Group (4c). When you
renew the distribution certificate, regenerate this profile too.

### 5. App in App Store Connect

TestFlight needs an app record: <https://appstoreconnect.apple.com/apps> >
**+** > **New App**. Platform iOS, name `dampchat` (any free name works),
Bundle ID `com.dampchat.dampchat`, SKU `dampchat`, Full Access.

### 6. App Store Connect API key (for the upload)

<https://appstoreconnect.apple.com/access/integrations/api> > **Team Keys**
> **+**. Name `GitHub Actions`, access **App Manager** > **Generate**.
Save the **Key ID** as `APP_STORE_CONNECT_KEY_ID` and the **Issuer ID**
(above the list) as `APP_STORE_CONNECT_ISSUER_ID`. **Download** the
`.p8` (only possible once) and:

```bash
base64 -w0 ~/Downloads/AuthKey_<KEY ID>.p8 | clip
```

Save it as `APP_STORE_CONNECT_KEY_BASE64`.

### 7. Build and install

1. Run **Actions > iOS TestFlight build > Run workflow** (or **Release
   builds** for every platform). The iOS job log shows `aps-environment`
   at the end of **Build signed .ipa**.
2. After 5 to 30 minutes the build appears in App Store Connect > your app
   > **TestFlight**. There is no export compliance question: the app's
   Info.plist sets `ITSAppUsesNonExemptEncryption` to NO, because dampchat
   only uses standard algorithms (AES, Curve25519, SHA-256 via vodozemac),
   which are exempt. Builds go to testers without a "Missing Compliance" stop.
3. Under **Internal Testing**, add a group with yourself as a tester and turn
   on **Enable automatic distribution** so each new build reaches it.
4. On the iPhone, install **TestFlight** from the App Store, open the
   invite, and install dampchat. New runs show up as updates there.

### Keeping TestFlight from expiring

TestFlight builds expire 90 days after upload, and testers can't open the
app after that. **TestFlight refresh** (`testflight-refresh.yml`) runs every
day at 09:17 UTC on a Linux runner (about a minute of Actions time). It asks
the App Store Connect API, with the same `APP_STORE_CONNECT_*` secrets the
upload uses, when the newest TestFlight build was uploaded
(`tool/ci/testflight_age.py`). Only when that build is 80 days old or more
does it run **iOS TestFlight build** on the latest `main`, so the macOS
minutes are spent about once every 80 days at most, and not at all while
you upload builds yourself: any upload, from **Release builds** or a
hand-started run, resets the clock. A build still processing counts, a
failed upload doesn't. The run's summary page says how old the newest build
is and when the next one is due.

The new build goes to internal testers on their own when the group has
**Enable automatic distribution** on (step 3 of **7. Build and install**
above), with no review. The
version is whatever `pubspec.yaml` on `main` has, and the build number is
the usual minutes count, so it installs as an update.

Started by hand (**Actions > TestFlight refresh > Run workflow**), it has
two options:

- **mode:** `check` (the default, same as the daily run) builds only if one
  is due; `dry-run` only reports the age and never builds; `force` skips
  the check and builds now.
- **max_age_days:** how old the newest build has to be (default 80).

If the macOS build fails (say the `xcode-27` runner isn't available), the
next day's check finds the old build again and retries, until one goes
through or the old build expires. Check the Actions tab if a failure email
arrives. GitHub turns off scheduled workflows in a **public** repository
after 60 days with no commits; if the repo goes public and goes quiet,
re-enable it on the workflow's Actions page.

Keep `~/dampchat-signing` somewhere safe (or delete it once the secrets are
saved: a new certificate can always be made the same way, it just needs a
new profile too). Certificates and profiles expire after a year.

## Installing the builds

- **Android:** download the `.apk` on the phone and open it. Android asks to
  allow installs from the browser the first time.
- **Windows:** run `-windows-x64-setup.exe`. It installs for your user
  only (no admin prompt) into `%LOCALAPPDATA%\Programs\dampchat` and adds
  a Start menu entry. The installer isn't code-signed, so SmartScreen
  warns the first time; choose **More info > Run anyway**. After that the
  app updates itself. Or unzip the `.zip` anywhere and run `dampchat.exe`
  (portable, no self-update).
- **Linux:** put the `.AppImage` in a folder you own (for example
  `~/Applications`), make it executable (file manager > Properties >
  Allow executing, or `chmod +x`) and run it. It adds itself to the app
  menu and updates itself. Or unpack the `.tar.gz` and run `./dampchat`
  (no self-update). Both need GTK 3 and WebKitGTK 4.1 (`libgtk-3-0`,
  `libwebkit2gtk-4.1-0` on Debian/Ubuntu).
- **iOS:** through TestFlight (see [iOS](#ios), step 7), with push. Or
  sign `-ios-unsigned.ipa` with Sideloadly or AltStore (no push). The
  signed `-ios.ipa` is App Store signed, so it doesn't install directly.

## Windows installer and updates

The Windows build makes an [Inno Setup](https://jrsoftware.org/isinfo.php)
installer from `windows/installer/dampchat.iss` (CI installs Inno Setup if
the runner lacks it). The Visual C++ runtime DLLs are copied next to
`dampchat.exe`, so it starts on PCs without the VC++ Redistributable.

An installed copy checks GitHub Releases 20 seconds after it starts and
every 6 hours (Settings > App info > Updates turns that off, and has
**Check now**). When a release has a higher build number, it asks; **Update
now** downloads the `-windows-x64-setup.exe`, checks it against the SHA-256
GitHub lists for it, runs it silently, closes dampchat, and the installer
opens the new version. Chats, keys and settings aren't in the install
folder, so they're kept (and kept on uninstall too). A downloaded update
doesn't trigger SmartScreen; only the first manual install does.

**Update token (only while the repo was private).** The app reads
`https://api.github.com/repos/mitchhymel/dampchat/releases/latest`. A public
repo answers that without a token, so builds made without the `UPDATE_TOKEN`
secret check for updates anonymously. That's the normal setup now.

Earlier builds, made while the repo was private, have a read-only
fine-grained token baked in. If GitHub rejects it (revoked or expired), the
updater drops it and asks again without one, so revoking it doesn't break
updates for copies that include this fallback. Copies older than the
fallback show "GitHub rejected this build's update token" and need one
manual reinstall. To retire the token after making the repo public:

1. Run a release (this version or later) and let installed copies update
   to it.
2. Make the repo public.
3. Delete the `UPDATE_TOKEN` secret from the "Release" environment.
4. Revoke the token under **GitHub Settings > Developer settings > Personal
   access tokens > Fine-grained tokens**.

If the repo is ever private again, make a new fine-grained token with
**Repository access:** only `dampchat` and **Contents: Read-only**, and add
it back as the `UPDATE_TOKEN` secret. Anyone with the installer can pull it
out of `dampchat.exe`, so give it nothing more.

**Code signing.** The installer and exe are unsigned. Signing them (for
example with Azure Trusted Signing, about $10 a month) would remove the
SmartScreen warning on the first install. It isn't set up.

## Linux AppImage and updates

The Linux build packs the same Flutter bundle as the `.tar.gz` into an
[AppImage](https://appimage.org/) with `tool/ci/build_appimage.sh`
(appimagetool, pinned in the script). GTK 3 and WebKitGTK 4.1 come from
the system, as with the tar.gz. AppImages built by current appimagetool
use a static runtime, so they don't need `libfuse2`; on a system with no
FUSE at all, run it with `--appimage-extract-and-run`.

**App menu.** When dampchat runs from the AppImage it writes
`~/.local/share/applications/com.dampchat.dampchat.desktop` (and its icon)
pointing at the AppImage, and rewrites it if the file moves. Docks use it
to pin the app and show the unread count. Settings > App info > **Show in
app menu** turns it off (and removes it). An entry with the same name that
dampchat didn't write (from `install-desktop-entry.sh` in the tar.gz, or
AppImageLauncher) is left alone.

**Updates.** Same checks as Windows (20 seconds after start, then every 6
hours, Settings > App info > Updates, same `UPDATE_TOKEN`). **Update now**
downloads the release's `-linux-x64.AppImage` into a hidden file next to
the running one, checks its SHA-256, makes it executable and renames it
over the old file (same name and path, so the menu entry and pins keep
working). dampchat then quits, and a small `sh` loop waits for it to exit
and starts the new file. The running copy isn't disturbed by the swap: it
keeps the old file open until it exits. The AppImage's folder must be
writable by you; one in `/opt` or `/usr` can't update itself (it says so).
Chats, keys and settings live in `~/.local/share/com.dampchat.dampchat`
and `~/.config`, not in the AppImage, so they're kept.

**Why AppImage.** It's the one common format that a normal user can
replace without root:

- **.deb / .rpm** install system-wide with `sudo`; the app can't update
  itself without a password prompt, and proper updates need an apt/dnf
  repository to host (and sign). One package per distro family.
- **Flatpak** updates well through Flathub or a self-hosted repo, but the
  app can't update itself (updates come from `flatpak update` or the
  software centre), and it needs a manifest, a runtime and a hosted repo.
  The sandbox also needs portals for notifications, files and calls.
- **Snap** updates through the Snap Store only.
- **AppImage** is one file the user owns, runs on most distros, and the
  app can swap it in place, like the Windows installer. Downsides: no
  sandbox, relies on the system's GTK/WebKitGTK, and no automatic menu
  entry (dampchat writes its own, above).

## Cost

Standard GitHub-hosted runners (Linux, Windows and macOS) are free and
unlimited for public repos, so these runs cost nothing while the repo is
public. If it's private, runs use the account's monthly allowance (2,000
minutes on GitHub Free), where macOS minutes count 10 times and Windows
minutes 2 times: one full release uses roughly 150 to 250 of those minutes,
mostly for iOS. Either way a full release takes a while, so running just the
platform you need is quicker: roughly 15 minutes for Android, 30 for
Windows, 5 for Linux, and 40 to 80 for each iOS workflow.

## iOS runners

iOS builds run on GitHub's `xcode-27` runner (Xcode 27.1, iOS 27.1 SDK).
Apps built with an older SDK are letterboxed on the iPhone Duo's inner
screen, and the iOS workflows print a warning if the SDK is older than 27.1.

Apple silicon macOS runners sometimes have no free capacity. GitHub then
cancels the job after about 15 minutes with "The job was not acquired by
Runner of type hosted even after multiple attempts". **Release builds** does
not retry on an older SDK: the iOS job just fails (shown as cancelled in the
release notes) and the other platforms are still published. Run **Release
builds** again later, or start the iOS workflow by hand. Started by hand,
the iOS workflows have a **Runner** choice; `macos-26-intel` still works
there, but its iOS 26 SDK build is letterboxed on iPhone Duo.
