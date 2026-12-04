import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // FlutterAppDelegate forwards notification callbacks (taps, foreground
    // presentation) to flutter_local_notifications and firebase_messaging.
    UNUserNotificationCenter.current().delegate = self
    // Ask for the APNs device token right away. With the implicit engine,
    // plugins register after launch, so firebase_messaging can miss its own
    // launch-time call; Firebase picks up the token once it arrives. This
    // doesn't show a prompt: the alert permission is asked from Dart.
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
