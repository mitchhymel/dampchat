import Foundation
import Security

/// Room keys (exported Megolm inbound sessions) the app shares with the
/// notification service extension, so pushes for encrypted messages can show
/// their text. The app writes them (AppDelegate's "dampchat/push" channel,
/// lib/notifications/push/ios_room_keys.dart); the extension only reads.
///
/// Kept in the same keychain access group as PushCredentials, one item per
/// room holding that room's most recent sessions, readable after the first
/// unlock (pushes arrive while the phone is locked) and never synced off the
/// device. Only stored while "Show message text" is on.
enum RoomKeys {
  private static let service = "com.dampchat.roomkeys"
  /// Senders start a new session every 100 messages or week, and each
  /// device in the room has its own, so a few dozen covers an active room.
  private static let perRoom = 30

  private struct Entry: Codable {
    var export: String
    var added: Double
  }

  private static var accessGroup: String? {
    guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
          !prefix.isEmpty, !prefix.hasPrefix("$") else { return nil }
    return prefix + "com.dampchat.dampchat.shared"
  }

  private static func query(roomId: String?) -> [String: Any] {
    var q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
    ]
    if let roomId = roomId { q[kSecAttrAccount as String] = roomId }
    if let group = accessGroup { q[kSecAttrAccessGroup as String] = group }
    return q
  }

  private static func entries(roomId: String) -> [String: Entry] {
    var q = query(roomId: roomId)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else { return [:] }
    return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
  }

  /// The exported session [sessionId] of [roomId], if the app shared it.
  static func export(roomId: String, sessionId: String) -> String? {
    entries(roomId: roomId)[sessionId]?.export
  }

  /// Adds sessions ([roomId: [sessionId: export]]), keeping the newest
  /// [perRoom] of each room. Returns how many rooms failed to save.
  @discardableResult
  static func save(_ rooms: [String: [String: String]]) -> Int {
    var failed = 0
    let now = Date().timeIntervalSince1970
    for (roomId, sessions) in rooms {
      var all = entries(roomId: roomId)
      var changed = false
      for (sessionId, export) in sessions where all[sessionId]?.export != export {
        all[sessionId] = Entry(export: export, added: now)
        changed = true
      }
      guard changed else { continue }
      if all.count > perRoom {
        let keep = all.sorted { $0.value.added > $1.value.added }.prefix(perRoom)
        all = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
      }
      guard let data = try? JSONEncoder().encode(all) else {
        failed += 1
        continue
      }
      let q = query(roomId: roomId)
      let update: [String: Any] = [
        kSecValueData as String: data,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      ]
      var status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
      if status == errSecItemNotFound {
        var add = q
        add.merge(update) { $1 }
        status = SecItemAdd(add as CFDictionary, nil)
      }
      if status != errSecSuccess { failed += 1 }
    }
    return failed
  }

  /// Forgets every shared key (sign-out, or "Show message text" off).
  static func clear() {
    SecItemDelete(query(roomId: nil) as CFDictionary)
  }
}
