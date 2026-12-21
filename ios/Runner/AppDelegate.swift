import AVFAudio
import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WebKit
// For setPluginRegistrantCallback: notification buttons run Dart in their own isolate.
import flutter_local_notifications
// For finding a plugin webview by its id (WebViewChannel).
import webview_flutter_wkwebview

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

  // Pushes from the notification service extension (not Firebase, not
  // flutter_local_notifications) are handled here.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let content = notification.request.content
    if content.userInfo["dampchat_call"] != nil {
      // The call notification is only for when the app is in the background.
      completionHandler([])
      return
    }
    if content.userInfo["dampchat"] != nil {
      // While dampchat is open, sync shows notifications itself.
      completionHandler([])
      return
    }
    super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    if info["dampchat_call"] != nil {
      CallNotificationChannel.handle(action: response.actionIdentifier)
      completionHandler()
      return
    }
    if info["dampchat"] != nil {
      if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
         let roomId = info["room_id"] as? String {
        PushChannel.opened(roomId: roomId)
      }
      completionHandler()
      return
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatKeyboardPaste") {
      KeyboardPaste.install(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatDrop") {
      DropChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatPush") {
      PushChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatCallNotification") {
      CallNotificationChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatHeadsetMute") {
      HeadsetMuteChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatScreenShare") {
      ScreenShareChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatShare") {
      ShareChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DampchatWebView") {
      WebViewChannel.register(registrar: registrar)
    }
  }
}

/// dampchat/webview: runs a script in every page and frame of a webview
/// before the page's own code (lib/media/platform/block_motion_io.dart).
enum WebViewChannel {
  static func register(registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "dampchat/webview", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "addStartScript":
        guard let args = call.arguments as? [String: Any],
              let id = args["id"] as? NSNumber,
              let script = args["script"] as? String,
              let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(
                forIdentifier: id.int64Value, withPluginRegistrar: registrar)
        else {
          result(FlutterError(code: "no_webview", message: "No such webview", details: nil))
          return
        }
        webView.configuration.userContentController.addUserScript(
          WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// dampchat/share: what other apps shared through the Share Extension
/// (ShareExtension/), waiting in the App Group (Shared/ShareInbox.swift).
/// `take` moves the files into tmp/shared and answers
/// `[{files: [path], text}]`. Dart asks on launch and whenever the app comes
/// back to the foreground, which is what the extension's dampchat://share
/// link does. See lib/share/share_receiver.dart.
enum ShareChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/share", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "take":
        DispatchQueue.global(qos: .userInitiated).async {
          let fm = FileManager.default
          let root = fm.temporaryDirectory.appendingPathComponent("shared", isDirectory: true)
          // Shares waiting in a composer are read when sent: only clear old ones.
          if let old = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey]) {
            let dayAgo = Date().addingTimeInterval(-24 * 60 * 60)
            for url in old {
              let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
              if date < dayAgo { try? fm.removeItem(at: url) }
            }
          }
          let shares = ShareInbox.takeAll(into: root)
          DispatchQueue.main.async { result(shares) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// dampchat/clipboard: reads images from the pasteboard, GIF data first so
/// GIFs copied from a keyboard (Gboard, the iOS GIF search) stay animated,
/// and copies images to it ("Copy image"). Flutter's own clipboard API only
/// does text. hasFiles / readFiles: files copied in the Files app (or
/// several photos at once) paste into the composer as attachments.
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
      case "hasFiles":
        // Types only, so iOS doesn't show its paste prompt.
        result(PastedFiles.fileItems(types: pasteboard.types(forItemSet: nil) ?? []) != nil)
      case "readFiles":
        guard let indexes = PastedFiles.fileItems(types: pasteboard.types(forItemSet: nil) ?? []) else {
          result([String]())
          return
        }
        let providers = pasteboard.itemProviders
        let picked = indexes.compactMap { $0 < providers.count ? providers[$0] : nil }
        PastedFiles.copy(providers: picked, folder: "pasted") { paths in result(paths) }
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

/// dampchat/keyboard_paste: images and files pasted by iOS itself rather
/// than through Flutter's menu, mainly the keyboard's paste suggestion above
/// the keys (iOS 27) after copying a photo or a file. Flutter's text view
/// (FlutterTextInputView) only pastes text: it refuses paste: for anything
/// else and ignores item providers. This patches that class at launch:
/// - paste: with images or files on the pasteboard copies them into
///   tmp/pasted and sends the paths ("files"), or if none load asks Dart to
///   paste ("paste"), which reads them through dampchat/clipboard;
/// - canPerformAction allows paste: for them, so iOS offers it;
/// - a paste configuration for images, media and documents plus
///   paste(itemProviders:) copies what iOS hands over into tmp/pasted and
///   sends the paths ("files").
/// Text keeps going through Flutter's own paste.
enum KeyboardPaste {
  private static var channel: FlutterMethodChannel?
  private static var installed = false

  private static let configuration = UIPasteConfiguration(
    acceptableTypeIdentifiers: [
      UTType.image, .audiovisualContent, .pdf, .archive, .spreadsheet, .presentation,
    ].map(\.identifier))

  static func install(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dampchat/keyboard_paste", binaryMessenger: messenger)
    if installed { return }
    guard let cls = NSClassFromString("FlutterTextInputView") else {
      NSLog("dampchat: FlutterTextInputView not found; keyboard paste of files is off")
      return
    }
    installed = true
    patchPaste(cls)
    patchCanPerform(cls)
    addPasteConfiguration(cls)
    addPasteItemProviders(cls)
  }

  /// Images or files on the pasteboard that Flutter's text paste would drop.
  /// Types only, so iOS doesn't show its paste prompt.
  private static func pasteboardHasNonText() -> Bool {
    let pasteboard = UIPasteboard.general
    if PastedFiles.fileItems(types: pasteboard.types(forItemSet: nil) ?? []) != nil {
      return true
    }
    return pasteboard.hasImages && !pasteboard.hasStrings
  }

  /// Copies the providers' files and sends their paths to Dart. With
  /// [fallback], asks Dart to read the clipboard itself if none loaded.
  /// Without [allowText], items that come with text are skipped, as Ctrl+V
  /// does; paste(itemProviders:) only gets the items our configuration took.
  private static func send(providers: [NSItemProvider], fallback: Bool, allowText: Bool) {
    let files = providers.filter {
      PastedFiles.fileType($0.registeredTypeIdentifiers, allowText: allowText) != nil
    }
    if files.isEmpty {
      if fallback { channel?.invokeMethod("paste", arguments: nil) }
      return
    }
    PastedFiles.copy(providers: files, folder: "pasted", allowText: allowText) { paths in
      if !paths.isEmpty {
        channel?.invokeMethod("files", arguments: paths)
      } else if fallback {
        channel?.invokeMethod("paste", arguments: nil)
      }
    }
  }

  /// Points [sel] on [cls] at [block]: an override on [cls] itself, so a
  /// method inherited from UIKit is left alone for every other class.
  private static func replace(_ cls: AnyClass, _ sel: Selector, _ method: Method, _ block: Any) {
    let imp = imp_implementationWithBlock(block)
    if !class_addMethod(cls, sel, imp, method_getTypeEncoding(method)) {
      method_setImplementation(method, imp)
    }
  }

  private static func patchPaste(_ cls: AnyClass) {
    let sel = #selector(UIResponderStandardEditActions.paste(_:))
    guard let method = class_getInstanceMethod(cls, sel) else { return }
    typealias Original = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
    let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
    let block: @convention(block) (AnyObject, AnyObject?) -> Void = { view, sender in
      if pasteboardHasNonText() {
        NSLog("dampchat: paste: with images or files, pasting as attachments")
        // Read now, inside the paste the user asked for: a read later from
        // Dart would show iOS's "Allow Paste" prompt.
        send(providers: UIPasteboard.general.itemProviders, fallback: true, allowText: false)
      } else {
        original(view, sel, sender)
      }
    }
    replace(cls, sel, method, block)
  }

  private static func patchCanPerform(_ cls: AnyClass) {
    let sel = #selector(UIResponder.canPerformAction(_:withSender:))
    guard let method = class_getInstanceMethod(cls, sel) else { return }
    typealias Original = @convention(c) (AnyObject, Selector, Selector, AnyObject?) -> Bool
    let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
    let paste = #selector(UIResponderStandardEditActions.paste(_:))
    let block: @convention(block) (AnyObject, Selector, AnyObject?) -> Bool = {
      view, action, sender in
      if original(view, sel, action, sender) { return true }
      return action == paste && pasteboardHasNonText()
    }
    replace(cls, sel, method, block)
  }

  private static func addPasteConfiguration(_ cls: AnyClass) {
    let sel = NSSelectorFromString("pasteConfiguration")
    guard let method = class_getInstanceMethod(UIResponder.self, sel) else { return }
    let block: @convention(block) (AnyObject) -> UIPasteConfiguration? = { _ in configuration }
    if !class_addMethod(cls, sel, imp_implementationWithBlock(block), method_getTypeEncoding(method)) {
      NSLog("dampchat: FlutterTextInputView already has a paste configuration")
    }
  }

  private static func addPasteItemProviders(_ cls: AnyClass) {
    let sel = NSSelectorFromString("pasteItemProviders:")
    guard let method = class_getInstanceMethod(UIResponder.self, sel) else { return }
    let block: @convention(block) (AnyObject, NSArray) -> Void = { _, items in
      let providers = items.compactMap { $0 as? NSItemProvider }
      NSLog("dampchat: paste(itemProviders:) with \(providers.count) item(s)")
      send(providers: providers, fallback: false, allowText: true)
    }
    if !class_addMethod(cls, sel, imp_implementationWithBlock(block), method_getTypeEncoding(method)) {
      NSLog("dampchat: FlutterTextInputView already has paste(itemProviders:)")
    }
  }
}

/// Turns pasteboard and drag items into files Dart can read.
enum PastedFiles {
  private static func isText(_ id: String) -> Bool {
    guard let type = UTType(id) else { return false }
    return type.conforms(to: .text) || type.conforms(to: .url)
  }

  /// The best type to load an item as: its first that is file data rather
  /// than text, a link, or a private type of the app it came from.
  /// With [allowText], an item that also has text (a photo copied from
  /// Safari comes with its link) still loads as its file.
  static func fileType(_ ids: [String], allowText: Bool = false) -> String? {
    if !allowText && ids.contains(where: isText) { return nil }
    return ids.first { id in
      guard !isText(id), let type = UTType(id), !type.isDynamic else { return false }
      return type.conforms(to: .data) || type.conforms(to: .content)
    }
  }

  /// Indexes of the pasteboard items to paste as files, or nil to leave
  /// the paste to text or the single-image path (which keeps GIFs
  /// animated). Items that come with text (Notes, Office) count as text.
  static func fileItems(types: [[String]]) -> [Int]? {
    let files = types.indices.filter { fileType(types[$0]) != nil }
    if files.isEmpty { return nil }
    if files.count == 1 {
      let ids = types[files[0]]
      let isImage = ids.contains { UTType($0)?.conforms(to: .image) ?? false }
      if isImage { return nil }
    }
    return files
  }

  /// Copies each item's file into tmp/[folder] (a provider's own copy is
  /// deleted once its callback returns), answering on the main thread with
  /// the paths, in order, of those that loaded.
  static func copy(
    providers: [NSItemProvider],
    folder: String,
    allowText: Bool = false,
    completion: @escaping ([String]) -> Void
  ) {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(folder, isDirectory: true)
    // Files waiting in the composer are read when sent: only clear old ones.
    if let old = try? fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: [.contentModificationDateKey]) {
      let dayAgo = Date().addingTimeInterval(-24 * 60 * 60)
      for url in old {
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
          .contentModificationDate ?? .distantPast
        if date < dayAgo { try? fm.removeItem(at: url) }
      }
    }
    var paths = [String?](repeating: nil, count: providers.count)
    let group = DispatchGroup()
    let lock = NSLock()
    let stamp = Int(Date().timeIntervalSince1970 * 1000)
    for (index, provider) in providers.enumerated() {
      guard let typeId = fileType(provider.registeredTypeIdentifiers, allowText: allowText)
      else { continue }
      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, error in
        defer { group.leave() }
        guard let url = url else {
          NSLog("dampchat: couldn't load a pasted or dropped item: \(String(describing: error))")
          return
        }
        var name = provider.suggestedName ?? url.lastPathComponent
        if name.isEmpty { name = "file-\(stamp)-\(index)" }
        if (name as NSString).pathExtension.isEmpty,
           let ext = UTType(typeId)?.preferredFilenameExtension {
          name += ".\(ext)"
        }
        name = name.replacingOccurrences(of: "/", with: "-")
        let dir = root.appendingPathComponent("\(stamp)-\(index)", isDirectory: true)
        let target = dir.appendingPathComponent(name)
        do {
          try fm.createDirectory(at: dir, withIntermediateDirectories: true)
          try fm.copyItem(at: url, to: target)
          lock.lock()
          paths[index] = target.path
          lock.unlock()
        } catch {
          NSLog("dampchat: couldn't copy \(name): \(error)")
        }
      }
    }
    group.notify(queue: .main) { completion(paths.compactMap { $0 }) }
  }
}

/// dampchat/drop: files dragged in from another app (Files, Photos, Safari;
/// iPad split view and iPhone both) and dropped on a room or thread. Dart
/// says with "setEnabled" whether a drop target is showing; this sends back
/// "over" (x, y in the view's points, which are Flutter's logical pixels),
/// "exit", and "drop" (x, y, paths) once the files are copied.
enum DropChannel {
  private static var channel: FlutterMethodChannel?
  private static let delegate = DropDelegate()
  private static weak var view: UIView?
  static var enabled = false

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/drop", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setEnabled":
        enabled = call.arguments as? Bool ?? false
        if enabled { attach() }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  /// Adds the drop interaction to the Flutter view, once.
  private static func attach() {
    if view != nil { return }
    let root = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.rootViewController is FlutterViewController }?
      .rootViewController
    guard let target = root?.view else { return }
    target.addInteraction(UIDropInteraction(delegate: delegate))
    view = target
  }

  static func send(_ method: String, _ args: Any?) {
    channel?.invokeMethod(method, arguments: args)
  }

  final class DropDelegate: NSObject, UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
      DropChannel.enabled && session.localDragSession == nil && session.items.contains {
        PastedFiles.fileType($0.itemProvider.registeredTypeIdentifiers) != nil
      }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
      guard let view = interaction.view else { return UIDropProposal(operation: .cancel) }
      let p = session.location(in: view)
      DropChannel.send("over", ["x": Double(p.x), "y": Double(p.y)])
      return UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
      DropChannel.send("exit", nil)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
      DropChannel.send("exit", nil)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
      guard let view = interaction.view else { return }
      let p = session.location(in: view)
      let providers = session.items.map { $0.itemProvider }
      PastedFiles.copy(providers: providers, folder: "dropped") { paths in
        DropChannel.send("drop", ["x": Double(p.x), "y": Double(p.y), "paths": paths])
      }
    }
  }
}

/// dampchat/push: the app's side of the notification service extension
/// (ios/NotificationService), which builds the notification for each push.
/// - setCredentials / clearCredentials: the homeserver, access token and
///   preview setting the extension uses, in the shared keychain group.
/// - storeRoomKeys / clearRoomKeys: room keys the extension decrypts
///   encrypted messages with (ios/Shared/RoomKeys.swift).
/// - removeDelivered: takes down notifications the extension showed for a
///   room (or all of them), e.g. once the room is read or the app has shown
///   its own, decrypted notification for it.
/// - deliveredRooms: rooms that have such a notification up.
/// - setBadge: the app icon's unread count.
enum PushChannel {
  private static var channel: FlutterMethodChannel?

  /// Room tapped in a push notification before Dart was listening (the tap
  /// launched the app).
  static var launchRoom: String?

  /// Whether a notification came from a push (the pusher's default_payload
  /// marks them "dampchat"; older Firebase pushes have gcm.message_id), not
  /// from the app itself.
  static func isRemote(_ content: UNNotificationContent) -> Bool {
    content.userInfo["dampchat"] != nil || content.userInfo["gcm.message_id"] != nil
  }

  private static func isRemote(_ n: UNNotification) -> Bool { isRemote(n.request.content) }

  /// The user tapped a push notification: open its room.
  static func opened(roomId: String) {
    if let channel = channel {
      channel.invokeMethod("openRoom", arguments: roomId)
    }
    launchRoom = roomId
  }

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/push", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "setCredentials":
        guard let homeserver = args["homeserver"] as? String,
              let token = args["accessToken"] as? String,
              let userId = args["userId"] as? String else {
          result(FlutterError(code: "bad_args", message: "Missing credentials", details: nil))
          return
        }
        let status = PushCredentials(
          homeserver: homeserver,
          accessToken: token,
          userId: userId,
          showPreview: args["showPreview"] as? Bool ?? true
        ).save()
        result(status == errSecSuccess)
      case "clearCredentials":
        PushCredentials.clear()
        RoomKeys.clear()
        result(nil)
      case "storeRoomKeys":
        // [roomId: [sessionId: exported session]]
        let rooms = (args["rooms"] as? [String: Any] ?? [:]).compactMapValues {
          $0 as? [String: String]
        }
        DispatchQueue.global(qos: .utility).async {
          let failed = RoomKeys.save(rooms)
          DispatchQueue.main.async { result(failed == 0) }
        }
      case "clearRoomKeys":
        RoomKeys.clear()
        result(nil)
      case "removeDelivered":
        let roomId = args["roomId"] as? String
        center.getDeliveredNotifications { list in
          let ids = list.filter { n in
            isRemote(n)
              && (roomId == nil || n.request.content.userInfo["room_id"] as? String == roomId)
          }.map { $0.request.identifier }
          if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
          DispatchQueue.main.async { result(ids.count) }
        }
      case "deliveredRooms":
        center.getDeliveredNotifications { list in
          let rooms = Set(list.filter(isRemote).compactMap {
            $0.request.content.userInfo["room_id"] as? String
          })
          DispatchQueue.main.async { result(Array(rooms)) }
        }
      case "takeLaunchRoom":
        result(launchRoom)
        launchRoom = nil
      case "setBadge":
        let count = args["count"] as? Int ?? 0
        if #available(iOS 16.0, *) {
          center.setBadgeCount(count) { _ in }
        } else {
          UIApplication.shared.applicationIconBadgeNumber = count
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }
}

/// dampchat/screen_share: whether this build can share the screen in calls.
/// That takes the broadcast upload extension (BroadcastExtension/) and the
/// App Group it shares with the app. CI builds without the extension's
/// provisioning profile, and sideloaded builds, leave them out, so the call
/// screen hides its Share screen button there. (Android uses this channel
/// for its foreground service.)
enum ScreenShareChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/screen_share", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "available":
        result(available)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static var available: Bool {
    let info = Bundle.main.infoDictionary ?? [:]
    guard let group = info["RTCAppGroupIdentifier"] as? String,
          let extensionId = info["RTCScreenSharingExtension"] as? String,
          FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil,
          let plugIns = Bundle.main.builtInPlugInsURL,
          let contents = try? FileManager.default.contentsOfDirectory(
            at: plugIns, includingPropertiesForKeys: nil)
    else { return false }
    return contents.contains { Bundle(url: $0)?.bundleIdentifier == extensionId }
  }
}

/// dampchat/call_notification: the "You're in a call" notification
/// (lib/calls/call_notification.dart). iOS notifications can't stay pinned
/// like Android's, so it's posted when the app goes to the background during
/// a call (the call keeps running: UIBackgroundModes audio) and taken down
/// when the app comes back. Its Mute/Unmute and Leave buttons run without
/// opening the app; tapping it opens the call.
enum CallNotificationChannel {
  private static var channel: FlutterMethodChannel?
  private static var title: String?
  private static var muted = false
  private static var status: String?
  private static var observers: [NSObjectProtocol] = []
  private static let identifier = "dampchat.call"

  /// Tapped before Dart was listening.
  private static var launchAction: String?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/call_notification", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "show":
        title = args["title"] as? String ?? "Call"
        muted = args["muted"] as? Bool ?? false
        status = args["status"] as? String
        registerCategories()
        if UIApplication.shared.applicationState != .active { post() }
        result(nil)
      case "hide":
        title = nil
        remove()
        result(nil)
      case "takeLaunchAction":
        result(launchAction)
        launchAction = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { _ in
        if title != nil { post() }
      },
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { _ in
        remove()
      },
    ]
  }

  static func handle(action: String) {
    let name: String
    switch action {
    case "mute", "unmute", "leave": name = action
    default: name = "open"
    }
    if let channel = channel {
      channel.invokeMethod("action", arguments: name)
    } else if name == "open" {
      launchAction = name
    }
  }

  private static var categoriesRegistered = false

  /// Adds our two categories (microphone on / off) next to the ones
  /// flutter_local_notifications registered.
  private static func registerCategories() {
    if categoriesRegistered { return }
    categoriesRegistered = true
    let leave = UNNotificationAction(identifier: "leave", title: "Leave call", options: [.destructive])
    let mute = UNNotificationAction(identifier: "mute", title: "Mute", options: [])
    let unmute = UNNotificationAction(identifier: "unmute", title: "Unmute", options: [])
    let live = UNNotificationCategory(
      identifier: "dampchat_call_live", actions: [mute, leave], intentIdentifiers: [], options: [])
    let silenced = UNNotificationCategory(
      identifier: "dampchat_call_muted", actions: [unmute, leave], intentIdentifiers: [], options: [])
    let center = UNUserNotificationCenter.current()
    center.getNotificationCategories { existing in
      let others = existing.filter { !$0.identifier.hasPrefix("dampchat_call") }
      center.setNotificationCategories(others.union([live, silenced]))
    }
  }

  private static func post() {
    guard let title = title else { return }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = status ?? (muted
      ? "You're in a call. Your microphone is off."
      : "You're in a call. Your microphone is on.")
    content.categoryIdentifier = muted ? "dampchat_call_muted" : "dampchat_call_live"
    content.userInfo = ["dampchat_call": true]
    content.threadIdentifier = "dampchat.call"
    if #available(iOS 15.0, *) {
      // No banner or sound: it's a status, not news.
      content.interruptionLevel = .passive
    }
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request)
  }

  private static func remove() {
    let center = UNUserNotificationCenter.current()
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
  }
}

/// Headset mute gestures during calls (lib/calls/platform/headset_mute.dart).
///
/// iOS 17+ gives every app an input mute (AVAudioApplication) that AirPods
/// and Beats mute gestures flip; the system silences the microphone itself.
/// While a call is on it is kept equal to the call's mute both ways, and
/// put back when the call ends. Older iOS has no such hook.
enum HeadsetMuteChannel {
  private static var channel: FlutterMethodChannel?
  private static var observer: NSObjectProtocol?
  private static var appMuted = false

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dampchat/headset_mute", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      let muted = args["muted"] as? Bool ?? false
      guard #available(iOS 17.0, *) else {
        result(nil)
        return
      }
      switch call.method {
      case "start":
        start(muted: muted)
        result(nil)
      case "setMuted":
        if observer != nil { apply(muted: muted) }
        result(nil)
      case "stop":
        stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  @available(iOS 17.0, *)
  private static func start(muted: Bool) {
    stop()
    observer = NotificationCenter.default.addObserver(
      forName: AVAudioApplication.inputMuteStateChangeNotification, object: nil, queue: .main
    ) { note in
      let value = note.userInfo?[AVAudioApplication.muteStateKey] as? NSNumber
      let nowMuted = value?.boolValue ?? AVAudioApplication.shared.isInputMuted
      // Our own change, or nothing new.
      if nowMuted == appMuted { return }
      appMuted = nowMuted
      channel?.invokeMethod(
        "muted", arguments: ["muted": nowMuted, "source": "AVAudioApplication input mute"])
    }
    apply(muted: muted)
  }

  @available(iOS 17.0, *)
  private static func apply(muted: Bool) {
    appMuted = muted
    if AVAudioApplication.shared.isInputMuted == muted { return }
    try? AVAudioApplication.shared.setInputMuted(muted)
  }

  @available(iOS 17.0, *)
  private static func stop() {
    if let observer = observer {
      NotificationCenter.default.removeObserver(observer)
    }
    let wasWatching = observer != nil
    observer = nil
    // A call never leaves the microphone muted for other uses of the app.
    if wasWatching && AVAudioApplication.shared.isInputMuted {
      try? AVAudioApplication.shared.setInputMuted(false)
    }
  }
}
