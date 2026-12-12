import ImageIO
import UIKit
import UniformTypeIdentifiers

/// dampchat in the iOS share sheet. Copies what was shared (files, photos,
/// videos, links, text) into the App Group's ShareInbox (Shared/ShareInbox.swift),
/// then opens dampchat, which asks which chat to send it to. If iOS doesn't
/// let the app open from here, the share waits until dampchat is next opened.
///
/// The extension does no Matrix work itself: picking the chat, encrypting
/// and uploading happen in the app, which has the account and keys.
class ShareViewController: UIViewController {
  private let status = UILabel()
  private var started = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.black.withAlphaComponent(0.35)

    let card = UIView()
    card.backgroundColor = .secondarySystemBackground
    card.layer.cornerRadius = 16
    card.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(card)

    let spinner = UIActivityIndicatorView(style: .medium)
    spinner.startAnimating()
    status.text = "Getting it ready for dampchat…"
    status.font = .preferredFont(forTextStyle: .body)
    status.numberOfLines = 0
    status.textAlignment = .center
    let stack = UIStackView(arrangedSubviews: [spinner, status])
    stack.axis = .vertical
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    card.addSubview(stack)

    NSLayoutConstraint.activate([
      card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      card.widthAnchor.constraint(equalToConstant: 260),
      stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
      stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
      stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
      stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
    ])
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !started else { return }
    started = true
    collect()
  }

  // MARK: Reading the shared items

  private func collect() {
    let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
      .flatMap { $0.attachments ?? [] }
    guard let folder = ShareInbox.newShareFolder() else {
      fail("dampchat couldn't get this ready. Try again from the app.")
      return
    }

    var files = [String?](repeating: nil, count: providers.count)
    var texts = [String?](repeating: nil, count: providers.count)
    let lock = NSLock()
    let group = DispatchGroup()

    for (index, provider) in providers.enumerated() {
      group.enter()
      load(provider, index: index, into: folder) { file, text in
        lock.lock()
        files[index] = file
        texts[index] = text
        lock.unlock()
        group.leave()
      }
    }

    group.notify(queue: .main) {
      let manifest = ShareInbox.Manifest(
        files: files.compactMap { $0 },
        text: Self.uniqueLines(texts.compactMap { $0 }).joined(separator: "\n"))
      if manifest.files.isEmpty && manifest.text.isEmpty {
        try? FileManager.default.removeItem(at: folder)
        self.fail("There was nothing dampchat could send in this share.")
        return
      }
      do {
        try ShareInbox.finish(folder: folder, manifest: manifest)
      } catch {
        try? FileManager.default.removeItem(at: folder)
        self.fail("dampchat couldn't get this ready. Try again from the app.")
        return
      }
      self.openApp()
    }
  }

  private static func uniqueLines(_ lines: [String]) -> [String] {
    var seen = Set<String>()
    return lines
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  private static func conforms(_ id: String, to type: UTType) -> Bool {
    UTType(id)?.conforms(to: type) ?? false
  }

  /// Loads one shared item: a file copied into [folder] (its name), or text.
  private func load(
    _ provider: NSItemProvider,
    index: Int,
    into folder: URL,
    completion: @escaping (_ file: String?, _ text: String?) -> Void
  ) {
    let ids = provider.registeredTypeIdentifiers

    // A file from Files or another document app.
    if ids.contains(where: { Self.conforms($0, to: .fileURL) }) {
      provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
        guard let url = item as? URL, url.isFileURL else {
          completion(nil, nil)
          return
        }
        completion(self.copy(url, index: index, into: folder), nil)
      }
      return
    }

    // Photos, videos, audio, PDFs and other file data.
    let fileType = ids.first { id in
      guard let type = UTType(id), !type.isDynamic else { return false }
      if type.conforms(to: .url) || type.conforms(to: .plainText) { return false }
      return type.conforms(to: .data) || type.conforms(to: .content)
    }
    if let fileType = fileType {
      provider.loadFileRepresentation(forTypeIdentifier: fileType) { url, error in
        // The provider deletes its copy once this returns: copy it now.
        guard let url = url else {
          NSLog("dampchat: couldn't load a shared item: \(String(describing: error))")
          completion(nil, nil)
          return
        }
        let name = self.copy(
          url, index: index, into: folder,
          suggestedName: provider.suggestedName, type: UTType(fileType))
        completion(name, nil)
      }
      return
    }

    // A link (Safari, YouTube, …).
    if ids.contains(where: { Self.conforms($0, to: .url) }) {
      provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
        if let url = item as? URL {
          completion(nil, url.absoluteString)
        } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
          completion(nil, url.absoluteString)
        } else {
          completion(nil, nil)
        }
      }
      return
    }

    // Plain text.
    if ids.contains(where: { Self.conforms($0, to: .plainText) }) {
      provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
        if let text = item as? String {
          completion(nil, text)
        } else if let data = item as? Data {
          completion(nil, String(data: data, encoding: .utf8))
        } else {
          completion(nil, nil)
        }
      }
      return
    }

    completion(nil, nil)
  }

  /// Copies [url] into its own numbered folder inside [folder] (so two files
  /// with the same name don't clash), turning HEIC photos into JPEG so every
  /// Matrix client can show them. Answers the path relative to [folder].
  private func copy(
    _ url: URL,
    index: Int,
    into folder: URL,
    suggestedName: String? = nil,
    type: UTType? = nil
  ) -> String? {
    let fm = FileManager.default
    let sub = "\(index)"
    let dir = folder.appendingPathComponent(sub, isDirectory: true)
    do {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    } catch {
      return nil
    }
    var name = url.lastPathComponent
    if let suggested = suggestedName, !suggested.isEmpty {
      name = (suggested as NSString).lastPathComponent
      // suggestedName often has no extension (Photos: "IMG_0001").
      if (name as NSString).pathExtension.isEmpty {
        let ext = url.pathExtension.isEmpty
          ? (type?.preferredFilenameExtension ?? "") : url.pathExtension
        if !ext.isEmpty { name += ".\(ext)" }
      }
    }
    if name.isEmpty { name = "file" }

    let accessing = url.startAccessingSecurityScopedResource()
    defer { if accessing { url.stopAccessingSecurityScopedResource() } }

    let isHeic = ["heic", "heif"].contains(url.pathExtension.lowercased())
      || (type.map { $0.conforms(to: .heic) || $0.conforms(to: .heif) } ?? false)
    if isHeic, let jpeg = Self.jpeg(from: url) {
      let jpegName = ((name as NSString).deletingPathExtension) + ".jpg"
      do {
        try jpeg.write(to: dir.appendingPathComponent(jpegName))
        return "\(sub)/\(jpegName)"
      } catch {
        // Fall back to the original file.
      }
    }
    do {
      try fm.copyItem(at: url, to: dir.appendingPathComponent(name))
      return "\(sub)/\(name)"
    } catch {
      NSLog("dampchat: couldn't copy a shared file: \(error)")
      return nil
    }
  }

  /// A HEIC/HEIF photo as JPEG, keeping its orientation and metadata.
  private static func jpeg(from url: URL) -> Data? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          CGImageSourceGetCount(source) > 0 else { return nil }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(
      data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImageFromSource(
      dest, source, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }

  // MARK: Handing over to the app

  private func openApp() {
    status.text = "Opening dampchat…"
    let url = ShareInbox.openURL
    // Extensions can't call UIApplication.shared or its open(_:), but the
    // application object is still in the responder chain: call its
    // openURL:options:completionHandler: through the Objective-C runtime
    // (iOS 18 dropped the older openURL: route, still tried as a fallback).
    var opened = false
    var responder: UIResponder? = self
    while let r = responder {
      if r is UIApplication {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        if r.responds(to: selector) {
          typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
          let open = unsafeBitCast(r.method(for: selector), to: Open.self)
          open(r, selector, url as NSURL, NSDictionary(), nil)
          opened = true
        }
        break
      }
      responder = r.next
    }
    if !opened {
      let selector = NSSelectorFromString("openURL:")
      responder = self
      while let r = responder {
        if r.responds(to: selector) {
          _ = r.perform(selector, with: url)
          opened = true
          break
        }
        responder = r.next
      }
    }
    if !opened {
      // dampchat picks the share up next time it's opened.
      status.text = "Ready. Open dampchat to choose a chat."
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.done() }
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.done() }
  }

  private func done() {
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }

  private func fail(_ message: String) {
    status.text = message
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
      self.extensionContext?.cancelRequest(
        withError: NSError(domain: "com.dampchat.share", code: 1))
    }
  }
}
