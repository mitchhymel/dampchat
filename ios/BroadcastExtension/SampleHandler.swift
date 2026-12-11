// Based on LiveKit's Flutter SDK example broadcast extension
// (github.com/livekit/client-sdk-flutter, v2.15.0, example/ios), Apache-2.0.
//
// iOS runs this extension, not the app, while the screen is broadcast:
// ReplayKit hands it the screen's frames, and it sends them as JPEGs over
// a Unix socket in the App Group's shared folder to the app, where
// flutter_webrtc (FlutterBroadcastScreenCapturer) turns them into the
// screen share track. The app's side reads RTCAppGroupIdentifier and
// RTCScreenSharingExtension from Runner/Info.plist.

import OSLog
import ReplayKit

let broadcastLogger = OSLog(subsystem: "com.dampchat.dampchat", category: "Broadcast")

private enum Constants {
    // Same App Group as the app (Runner.entitlements, Info.plist).
    static let appGroupIdentifier = "group.com.dampchat.dampchat"
}

class SampleHandler: RPBroadcastSampleHandler {

    private var clientConnection: SocketConnection?
    private var uploader: SampleUploader?

    var socketFilePath: String {
        let sharedContainer = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Constants.appGroupIdentifier)
        return sharedContainer?.appendingPathComponent("rtc_SSFD").path ?? ""
    }

    override init() {
        super.init()
        if let connection = SocketConnection(filePath: socketFilePath) {
            clientConnection = connection
            setupConnection()
            uploader = SampleUploader(connection: connection)
        }
        os_log(.debug, log: broadcastLogger, "%{public}s", socketFilePath)
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        // Tells the app (livekit_client's BroadcastManager) to publish the
        // screen share track, which opens the socket we connect to.
        DarwinNotificationCenter.shared.postNotification(.broadcastStarted)
        // The app's "Stop sharing" button, or leaving the call.
        DarwinNotificationCenter.shared.observe(.broadcastRequestStop) { [weak self] in
            self?.finish(message: "Screen sharing stopped")
        }
        openConnection()
    }

    override func broadcastPaused() {}

    override func broadcastResumed() {}

    override func broadcastFinished() {
        DarwinNotificationCenter.shared.stopObserving(.broadcastRequestStop)
        DarwinNotificationCenter.shared.postNotification(.broadcastStopped)
        clientConnection?.close()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case RPSampleBufferType.video:
            uploader?.send(sample: sampleBuffer)
        default:
            break
        }
    }
}

private extension SampleHandler {

    func setupConnection() {
        clientConnection?.didClose = { [weak self] error in
            os_log(.debug, log: broadcastLogger, "client connection did close \(String(describing: error))")
            if let error = error {
                self?.finishBroadcastWithError(error)
            } else {
                // The app stopped sharing or left the call.
                self?.finish(message: "Screen sharing stopped")
            }
        }
    }

    /// Ends the broadcast. iOS shows [message] in its "Screen Broadcast
    /// stopped" alert; an NSError reads better there than a Swift error.
    func finish(message: String) {
        // broadcastFinished() isn't always called after this, so tell the
        // app here too (it ignores a repeat).
        DarwinNotificationCenter.shared.stopObserving(.broadcastRequestStop)
        DarwinNotificationCenter.shared.postNotification(.broadcastStopped)
        let error = NSError(domain: RPRecordingErrorDomain, code: 10001, userInfo: [NSLocalizedDescriptionKey: message])
        finishBroadcastWithError(error)
    }

    func openConnection() {
        // The app opens its socket once it has published the track, so keep
        // trying for a moment.
        let queue = DispatchQueue(label: "broadcast.connectTimer")
        let timer = DispatchSource.makeTimerSource(queue: queue)
        var attempts = 0
        timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in
            if self?.clientConnection?.open() == true {
                timer.cancel()
                return
            }
            attempts += 1
            // ~10 s: dampchat isn't in a call (the broadcast was started
            // from Control Center), so there's nothing to send to.
            if attempts > 100 {
                timer.cancel()
                self?.finish(message: "Join a call in Dampchat first, then tap Share screen.")
            }
        }
        timer.resume()
    }
}
