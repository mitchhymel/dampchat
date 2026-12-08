import Foundation
import Security

/// What the notification service extension needs to fetch a pushed event:
/// the homeserver, an access token and a few notification settings. The app
/// writes it (see AppDelegate's "dampchat/push" channel) into a keychain
/// access group the app and the extension share.
struct PushCredentials: Codable {
  var homeserver: String
  var accessToken: String
  var userId: String
  /// Settings › Notifications › "Show message text".
  var showPreview: Bool

  private static let service = "com.dampchat.push"
  private static let account = "credentials"

  /// "<team id>.com.dampchat.dampchat.shared". The team prefix is only known
  /// at build time, so Info.plist carries it as AppIdentifierPrefix.
  private static var accessGroup: String? {
    guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
          !prefix.isEmpty, !prefix.hasPrefix("$") else { return nil }
    return prefix + "com.dampchat.dampchat.shared"
  }

  private static func query() -> [String: Any] {
    var q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    if let group = accessGroup { q[kSecAttrAccessGroup as String] = group }
    return q
  }

  static func load() -> PushCredentials? {
    var q = query()
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else { return nil }
    return try? JSONDecoder().decode(PushCredentials.self, from: data)
  }

  @discardableResult
  func save() -> OSStatus {
    guard let data = try? JSONEncoder().encode(self) else { return errSecParam }
    let q = PushCredentials.query()
    let update: [String: Any] = [
      kSecValueData as String: data,
      // Pushes arrive while the phone is locked.
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    var status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      var add = q
      add.merge(update) { $1 }
      status = SecItemAdd(add as CFDictionary, nil)
    }
    return status
  }

  static func clear() {
    SecItemDelete(query() as CFDictionary)
  }
}
