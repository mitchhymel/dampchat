import Foundation

/// Where the Share Extension (ShareExtension/) leaves what another app
/// shared, for the app to pick up: one folder per share in the App Group's
/// ShareInbox folder, holding the files and a share.json written last.
/// Compiled into both the app and the extension.
enum ShareInbox {
  static let group = "group.com.dampchat.dampchat"

  /// Opens dampchat from the extension (CFBundleURLTypes in Runner/Info.plist).
  static let openURL = URL(string: "dampchat://share")!

  private static let manifestName = "share.json"

  struct Manifest: Codable {
    /// File names in the share's folder, in the order they were shared.
    var files: [String]
    /// Shared text and links, one per line.
    var text: String
  }

  static var root: URL? {
    FileManager.default
      .containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("ShareInbox", isDirectory: true)
  }

  /// A new, empty folder for one share.
  static func newShareFolder() -> URL? {
    guard let root = root else { return nil }
    let folder = root.appendingPathComponent(
      "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString)", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      return folder
    } catch {
      NSLog("dampchat: couldn't make a share folder: \(error)")
      return nil
    }
  }

  /// Marks a share as complete: the app only takes folders with a manifest.
  static func finish(folder: URL, manifest: Manifest) throws {
    let data = try JSONEncoder().encode(manifest)
    try data.write(to: folder.appendingPathComponent(manifestName), options: .atomic)
  }

  /// Moves every complete share into [destination] (the app's own temp
  /// folder) and returns them, oldest first, as `{files: [path], text}`.
  /// Folders without a manifest are left for the extension to finish,
  /// unless they're over an hour old (an extension that was killed).
  static func takeAll(into destination: URL) -> [[String: Any]] {
    let fm = FileManager.default
    guard let root = root,
          let folders = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.creationDateKey])
    else { return [] }
    try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
    var out: [[String: Any]] = []
    let hourAgo = Date().addingTimeInterval(-60 * 60)
    for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let manifestURL = folder.appendingPathComponent(manifestName)
      guard let data = try? Data(contentsOf: manifestURL),
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
      else {
        let created = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        if (created ?? .distantPast) < hourAgo { try? fm.removeItem(at: folder) }
        continue
      }
      let target = destination.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
      try? fm.removeItem(at: target)
      var paths: [String] = []
      do {
        try fm.moveItem(at: folder, to: target)
        for name in manifest.files {
          let file = target.appendingPathComponent(name)
          if fm.fileExists(atPath: file.path) { paths.append(file.path) }
        }
      } catch {
        NSLog("dampchat: couldn't take a share: \(error)")
        try? fm.removeItem(at: folder)
      }
      out.append(["files": paths, "text": manifest.text])
    }
    return out
  }
}
