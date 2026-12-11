// Based on LiveKit's Flutter SDK example broadcast extension
// (github.com/livekit/client-sdk-flutter, v2.15.0, example/ios), Apache-2.0.
// Adds observing, so the app can ask the extension to stop.

import Foundation

/// Names livekit_client's BroadcastManager (in the app) posts and listens for.
enum DarwinNotification: String {
    case broadcastStarted = "iOS_BroadcastStarted"
    case broadcastStopped = "iOS_BroadcastStopped"
    case broadcastRequestStop = "iOS_BroadcastRequestStop"
}

final class DarwinNotificationCenter {

    static let shared = DarwinNotificationCenter()

    private let notificationCenter = CFNotificationCenterGetDarwinNotifyCenter()
    private var handlers: [String: () -> Void] = [:]

    func postNotification(_ name: DarwinNotification) {
        CFNotificationCenterPostNotification(notificationCenter, CFNotificationName(rawValue: name.rawValue as CFString), nil, nil, true)
    }

    /// Calls [handler] whenever [name] is posted, until [stopObserving].
    func observe(_ name: DarwinNotification, handler: @escaping () -> Void) {
        handlers[name.rawValue] = handler
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CFNotificationCenterAddObserver(notificationCenter, observer, { _, observer, name, _, _ in
            guard let observer, let name else { return }
            let center = Unmanaged<DarwinNotificationCenter>.fromOpaque(observer).takeUnretainedValue()
            center.handlers[name.rawValue as String]?()
        }, name.rawValue as CFString, nil, .deliverImmediately)
    }

    func stopObserving(_ name: DarwinNotification) {
        handlers[name.rawValue] = nil
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CFNotificationCenterRemoveObserver(notificationCenter, observer, CFNotificationName(name.rawValue as CFString), nil)
    }
}
