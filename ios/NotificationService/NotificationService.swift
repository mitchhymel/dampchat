import UserNotifications

/// Runs for every push before iOS shows it (the pusher's default_payload
/// sets mutable-content, see lib/notifications/push/pushers.dart), even when dampchat isn't
/// running (or was swiped away). Pushes only carry a room id and an event id
/// (`event_id_only`), so this fetches the event from the homeserver and
/// turns it into a readable notification: room, sender and text.
///
/// Encrypted messages are decrypted with room keys the app shares through
/// the keychain (RoomKeys.swift, Megolm.swift) while "Show message text" is
/// on. A message in a session the app hasn't seen yet (the sender started a
/// new one while dampchat wasn't running) still says "Encrypted message";
/// once the app opens, its own decrypted notification replaces this one.
final class NotificationService: UNNotificationServiceExtension {
  private var contentHandler: ((UNNotificationContent) -> Void)?
  private var bestAttempt: UNMutableNotificationContent?
  private let lock = NSLock()

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    self.contentHandler = contentHandler
    let info = request.content.userInfo
    // Sygnal's APNs pushes carry "unread_count"; Firebase ones "unread".
    let unread = Self.int(info["unread_count"]) ?? Self.int(info["unread"])
    let eventId = info["event_id"] as? String ?? ""
    let roomId = info["room_id"] as? String ?? ""

    // A push with no event only updates the badge (a room was read, maybe
    // on another device). Empty content means iOS shows nothing.
    if eventId.isEmpty || roomId.isEmpty {
      let silent = UNMutableNotificationContent()
      if let unread = unread { silent.badge = NSNumber(value: unread) }
      finish(silent)
      return
    }

    let content =
      (request.content.mutableCopy() as? UNMutableNotificationContent)
      ?? UNMutableNotificationContent()
    content.threadIdentifier = roomId
    if let unread = unread { content.badge = NSNumber(value: unread) }
    content.title = "Dampchat"
    content.body = "New message"
    content.sound = .default
    bestAttempt = content

    guard let credentials = PushCredentials.load() else {
      finish(content)
      return
    }
    Task {
      await Self.describe(
        eventId: eventId, roomId: roomId, credentials: credentials, into: content)
      self.finish(content)
    }
  }

  override func serviceExtensionTimeWillExpire() {
    // Out of time: show what we have.
    if let content = bestAttempt { finish(content) }
  }

  private func finish(_ content: UNNotificationContent) {
    lock.lock()
    let handler = contentHandler
    contentHandler = nil
    lock.unlock()
    handler?(content)
  }

  private static func int(_ value: Any?) -> Int? {
    if let n = value as? Int { return n }
    if let s = value as? String { return Int(s) }
    if let n = value as? NSNumber { return n.intValue }
    return nil
  }

  // MARK: - Building the text

  private static func describe(
    eventId: String,
    roomId: String,
    credentials: PushCredentials,
    into content: UNMutableNotificationContent
  ) async {
    let api = MatrixApi(credentials: credentials)
    guard let event = await api.event(roomId: roomId, eventId: eventId) else { return }
    let sender = event["sender"] as? String ?? ""
    var type = event["type"] as? String ?? ""
    var body = event["content"] as? [String: Any] ?? [:]
    if type == "m.room.encrypted", credentials.showPreview,
      let decrypted = decrypt(roomId: roomId, content: body)
    {
      type = decrypted.type
      body = decrypted.content
    }

    async let roomNameResult = api.roomName(roomId: roomId)
    async let senderNameResult = api.displayName(roomId: roomId, userId: sender)
    let roomName = await roomNameResult
    let senderName = await senderNameResult ?? localpart(sender)

    let isInvite =
      type == "m.room.member" && event["state_key"] as? String == credentials.userId
      && body["membership"] as? String == "invite"
    let isCall =
      type == "m.call.invite" || type.contains("call.notify")
      || type.contains("rtc.notification")

    if isInvite {
      content.title = "Invitation · \(roomName ?? senderName)"
      content.body = "\(senderName) invited you"
      return
    }
    if isCall {
      content.title = roomName ?? senderName
      content.body = "\(senderName) is calling"
      return
    }

    // Rooms without a name are usually direct chats: the sender is the title.
    content.title = roomName ?? senderName
    guard credentials.showPreview else {
      content.body = "New message"
      return
    }
    let text = preview(type: type, content: body, senderName: senderName)
    content.body = roomName != nil ? "\(senderName): \(text)" : text
  }

  /// The decrypted type and content of an `m.room.encrypted` event, if the
  /// app shared the key for its session.
  private static func decrypt(roomId: String, content: [String: Any])
    -> (type: String, content: [String: Any])?
  {
    guard content["algorithm"] as? String == "m.megolm.v1.aes-sha2",
      let sessionId = content["session_id"] as? String,
      let ciphertext = content["ciphertext"] as? String,
      let export = RoomKeys.export(roomId: roomId, sessionId: sessionId),
      let result = try? Megolm.decrypt(ciphertext: ciphertext, sessionExport: export),
      let payload = (try? JSONSerialization.jsonObject(with: result.plaintext))
        as? [String: Any],
      // The room id inside the encryption stops a message being replayed
      // into another room.
      payload["room_id"] as? String == roomId,
      let type = payload["type"] as? String
    else { return nil }
    return (type, payload["content"] as? [String: Any] ?? [:])
  }

  private static func preview(type: String, content: [String: Any], senderName: String)
    -> String
  {
    switch type {
    case "m.room.encrypted":
      return "Encrypted message"
    case "m.sticker":
      return "Sent a sticker"
    case "m.room.message":
      // An edit: show the new text.
      let relation = content["m.relates_to"] as? [String: Any]
      if relation?["rel_type"] as? String == "m.replace",
        let newContent = content["m.new_content"] as? [String: Any]
      {
        return preview(type: type, content: newContent, senderName: senderName)
      }
      let text = stripReplyFallback(content["body"] as? String ?? "")
      switch content["msgtype"] as? String {
      case "m.image": return "Sent an image"
      case "m.video": return "Sent a video"
      case "m.audio": return "Sent an audio message"
      case "m.file": return "Sent a file"
      case "m.location": return "Shared a location"
      case "m.emote": return "* \(senderName) \(text)"
      default: return text.isEmpty ? "New message" : text
      }
    default:
      return "New message"
    }
  }

  /// Older clients put the message being replied to at the top of the body
  /// as "> " lines.
  private static func stripReplyFallback(_ body: String) -> String {
    let lines = body.components(separatedBy: "\n")
    guard lines.first?.hasPrefix("> ") == true else { return body }
    let rest = lines.drop { $0.hasPrefix(">") }.drop { $0.isEmpty }
    return rest.joined(separator: "\n")
  }

  private static func localpart(_ userId: String) -> String {
    guard userId.hasPrefix("@") else { return userId }
    return String(userId.dropFirst().prefix { $0 != ":" })
  }
}

/// The few client-server API calls the extension needs.
private struct MatrixApi {
  let credentials: PushCredentials

  private var session: URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 8
    return URLSession(configuration: config)
  }

  func event(roomId: String, eventId: String) async -> [String: Any]? {
    await get("rooms/\(escape(roomId))/event/\(escape(eventId))")
  }

  func roomName(roomId: String) async -> String? {
    if let name = await get("rooms/\(escape(roomId))/state/m.room.name")?["name"] as? String,
      !name.isEmpty
    {
      return name
    }
    return nil
  }

  func displayName(roomId: String, userId: String) async -> String? {
    guard !userId.isEmpty else { return nil }
    let member = await get("rooms/\(escape(roomId))/state/m.room.member/\(escape(userId))")
    if let name = member?["displayname"] as? String, !name.isEmpty { return name }
    return nil
  }

  private func escape(_ part: String) -> String {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "/?#[]@!$&'()*+,;=:")
    return part.addingPercentEncoding(withAllowedCharacters: allowed) ?? part
  }

  private func get(_ path: String) async -> [String: Any]? {
    var base = credentials.homeserver
    while base.hasSuffix("/") { base.removeLast() }
    guard let url = URL(string: "\(base)/_matrix/client/v3/\(path)") else { return nil }
    var request = URLRequest(url: url)
    request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
    guard let (data, response) = try? await session.data(for: request),
      (response as? HTTPURLResponse)?.statusCode == 200
    else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }
}
