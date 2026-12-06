import Flutter
import UIKit
import UserNotifications
// For setPluginRegistrantCallback: notification buttons run Dart in their own isolate.
import flutter_local_notifications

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
    // "Mark as read" on a notification runs in a background isolate when
    // the app isn't running; it needs the plugins (database, HTTP) there too.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatClipboard") {
      ClipboardChannel.register(messenger: registrar.messenger())
    }
  }
}

/// dampchat/clipboard: reads images from the pasteboard, GIF data first so
/// GIFs copied from a keyboard (Gboard, the iOS GIF search) stay animated,
/// and copies images to it ("Copy image"). Flutter's own clipboard API only
/// does text.
enum ClipboardChannel {
  private static var channel: FlutterMethodChannel?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/clipboard", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let pasteboard = UIPasteboard.general
      switch call.method {
      case "hasImage":
        // Doesn't read the contents, so iOS doesn't show its paste prompt.
        result(pasteboard.hasImages)
      case "readImage":
        var out: [String: Any] = [:]
        if let gif = pasteboard.data(forPasteboardType: "com.compuserve.gif") {
          out["gif"] = FlutterStandardTypedData(bytes: gif)
        } else if let png = pasteboard.data(forPasteboardType: "public.png") {
          out["png"] = FlutterStandardTypedData(bytes: png)
        } else if let jpeg = pasteboard.data(forPasteboardType: "public.jpeg") {
          out["jpeg"] = FlutterStandardTypedData(bytes: jpeg)
        } else if let image = pasteboard.image, let png = image.pngData() {
          out["png"] = FlutterStandardTypedData(bytes: png)
        }
        if !out.isEmpty {
          out["hasText"] = pasteboard.hasStrings
        }
        result(out.isEmpty ? nil : out)
      case "writeImage":
        // PNG for everyone, plus the GIF itself so apps that take GIFs
        // (Messages, Discord) paste it animated.
        guard let args = call.arguments as? [String: Any],
              let png = args["png"] as? FlutterStandardTypedData else {
          result(FlutterError(code: "bad_args", message: "No image", details: nil))
          return
        }
        var item: [String: Any] = ["public.png": png.data]
        if let gif = args["gif"] as? FlutterStandardTypedData {
          item["com.compuserve.gif"] = gif.data
        }
        pasteboard.setItems([item])
        // iOS shows no confirmation of its own.
        result(false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }
}
