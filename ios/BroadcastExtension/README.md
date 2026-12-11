# Broadcast upload extension (iOS screen sharing)

iOS only lets an app capture the whole screen, including other apps,
through a ReplayKit broadcast upload extension. This target
(`com.dampchat.dampchat.BroadcastExtension`) is that extension. It shares the
App Group `group.com.dampchat.dampchat` with the app, and sends the screen's
frames over a Unix socket in the group's folder. In the app, flutter_webrtc
reads them and livekit_client publishes them as the call's screen share
track. See docs/calls.md > Screen sharing.

`Atomic.swift`, `SampleUploader.swift` and `SocketConnection.swift` are
copied unchanged from LiveKit's Flutter SDK example
(https://github.com/livekit/client-sdk-flutter, tag v2.15.0, `example/ios`,
Apache License 2.0; originally written by Alex-Dan Bumbu for Jitsi).
`SampleHandler.swift` and `DarwinNotificationCenter.swift` are based on the
same example, changed to stop when the app asks and to give up when no call
is listening.

Signing: the extension has its own App ID and provisioning profile
(GitHub secret `IOS_BROADCAST_PROVISIONING_PROFILE_BASE64`). CI builds
without that secret leave the extension and the App Group out, and the app
hides its Share screen button on iOS. See docs/releases.md#ios.
