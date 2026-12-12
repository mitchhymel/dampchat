import CommonCrypto
import CryptoKit
import Foundation

/// Decrypts Matrix room messages (`m.megolm.v1.aes-sha2`) in the
/// notification service extension, with room keys the app shares through
/// the keychain (RoomKeys.swift).
///
/// The extension can't run the app's Dart/Rust crypto, but Megolm itself is
/// small: a hash ratchet (HMAC-SHA256), HKDF-SHA256, AES-256-CBC, a truncated
/// HMAC and an Ed25519 signature. This follows the spec
/// (https://gitlab.matrix.org/matrix-org/olm/-/blob/master/docs/megolm.md)
/// and is checked against vodozemac's output (tool/ios/megolm_vectors.json,
/// test harness in tool/ios/megolm_test/).
///
/// It only reads keys; it never changes the app's sessions.
enum Megolm {
  enum Failure: Error {
    case badSessionExport
    case badMessage
    /// The message is older than the first index the shared key can decrypt.
    case unknownIndex
    case badMac
    case badSignature
    case decryptFailed
  }

  /// Decrypts [ciphertext] (the event's `content.ciphertext`) with an
  /// exported inbound session (`InboundGroupSession.exportAt`, the format
  /// key exports and key forwards use). Returns the plaintext event JSON.
  static func decrypt(ciphertext: String, sessionExport: String) throws -> (
    plaintext: Data, index: UInt32
  ) {
    // Session export: 0x01 | u32 first index (big endian) | 4 x 32 byte
    // ratchet | 32 byte Ed25519 signing key.
    guard let export = base64(sessionExport), export.count == 165, export[0] == 0x01 else {
      throw Failure.badSessionExport
    }
    let firstIndex = export[1..<5].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    let ratchet = Array(export[5..<133])
    let signingKey = Data(export[133..<165])

    // Message: 0x03 | protobuf (1: index varint, 2: ciphertext bytes) |
    // 8 byte MAC | 64 byte signature.
    guard let message = base64(ciphertext), message.count > 1 + 8 + 64, message[0] == 0x03 else {
      throw Failure.badMessage
    }
    let signed = message[0..<(message.count - 64)]
    let signature = message[(message.count - 64)...]
    let body = Array(message[0..<(message.count - 72)])
    let mac = Array(message[(message.count - 72)..<(message.count - 64)])

    let key = try Curve25519.Signing.PublicKey(rawRepresentation: signingKey)
    guard key.isValidSignature(Data(signature), for: Data(signed)) else {
      throw Failure.badSignature
    }

    var index: UInt32?
    var encrypted: [UInt8]?
    var reader = ProtobufReader(bytes: body, position: 1)
    while !reader.atEnd {
      guard let tag = reader.varint() else { throw Failure.badMessage }
      switch tag {
      case 0x08:
        guard let value = reader.varint(), value <= UInt64(UInt32.max) else {
          throw Failure.badMessage
        }
        index = UInt32(value)
      case 0x12:
        guard let bytes = reader.lengthDelimited() else { throw Failure.badMessage }
        encrypted = bytes
      default:
        // Unknown fields are skipped, as protobuf requires.
        guard reader.skip(wireType: tag & 0x7) else { throw Failure.badMessage }
      }
    }
    guard let index = index, let encrypted = encrypted else { throw Failure.badMessage }
    guard index >= firstIndex else { throw Failure.unknownIndex }

    var parts = Ratchet(data: ratchet, counter: firstIndex)
    parts.advance(to: index)

    let material = HKDF<SHA256>.deriveKey(
      inputKeyMaterial: SymmetricKey(data: parts.bytes),
      salt: Data(),
      info: Data("MEGOLM_KEYS".utf8),
      outputByteCount: 80
    ).withUnsafeBytes { Array($0) }
    let aesKey = Array(material[0..<32])
    let macKey = SymmetricKey(data: material[32..<64])
    let iv = Array(material[64..<80])

    let expected = Array(HMAC<SHA256>.authenticationCode(for: body, using: macKey)).prefix(8)
    guard Array(expected) == mac else { throw Failure.badMac }

    guard let plaintext = aesCbcDecrypt(encrypted, key: aesKey, iv: iv) else {
      throw Failure.decryptFailed
    }
    return (plaintext, index)
  }

  /// Unpadded (or padded) standard base64, as Matrix uses.
  static func base64(_ string: String) -> Data? {
    var s = string.trimmingCharacters(in: .whitespaces)
    while s.count % 4 != 0 { s.append("=") }
    return Data(base64Encoded: s)
  }

  private static func aesCbcDecrypt(_ data: [UInt8], key: [UInt8], iv: [UInt8]) -> Data? {
    var out = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
    var moved = 0
    let status = CCCrypt(
      CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
      key, key.count, iv, data, data.count, &out, out.count, &moved)
    guard status == kCCSuccess else { return nil }
    return Data(out[0..<moved])
  }
}

/// The Megolm ratchet: four 32 byte parts R0..R3. R(i) rehashes every
/// 2^(8*(3-i)) messages and reseeds the parts after it.
private struct Ratchet {
  private var parts: [[UInt8]]
  private var counter: UInt32

  init(data: [UInt8], counter: UInt32) {
    parts = (0..<4).map { Array(data[($0 * 32)..<($0 * 32 + 32)]) }
    self.counter = counter
  }

  var bytes: [UInt8] { parts.flatMap { $0 } }

  /// R(to) = HMAC-SHA256(key: R(from), message: [to]).
  private static func rehash(_ from: [UInt8], _ to: Int) -> [UInt8] {
    Array(HMAC<SHA256>.authenticationCode(for: [UInt8(to)], using: SymmetricKey(data: from)))
  }

  /// megolm_advance_to from libolm.
  mutating func advance(to target: UInt32) {
    for j in 0..<4 {
      let shift = UInt32((3 - j) * 8)
      let mask: UInt32 = shift == 32 ? 0 : (~UInt32(0)) << shift
      var steps = ((target >> shift) &- (counter >> shift)) & 0xff
      if steps == 0 { continue }
      while steps > 1 {
        parts[j] = Self.rehash(parts[j], j)
        steps -= 1
      }
      let source = parts[j]
      for k in stride(from: 3, through: j, by: -1) {
        parts[k] = Self.rehash(source, k)
      }
      counter = target & mask
    }
  }
}

private struct ProtobufReader {
  let bytes: [UInt8]
  var position: Int

  var atEnd: Bool { position >= bytes.count }

  mutating func varint() -> UInt64? {
    var value: UInt64 = 0
    var shift: UInt64 = 0
    while position < bytes.count, shift < 64 {
      let byte = bytes[position]
      position += 1
      value |= UInt64(byte & 0x7f) << shift
      if byte < 0x80 { return value }
      shift += 7
    }
    return nil
  }

  mutating func lengthDelimited() -> [UInt8]? {
    guard let length = varint(), length <= UInt64(bytes.count - position) else { return nil }
    let end = position + Int(length)
    defer { position = end }
    return Array(bytes[position..<end])
  }

  mutating func skip(wireType: UInt64) -> Bool {
    switch wireType {
    case 0: return varint() != nil
    case 1: position += 8
    case 2: return lengthDelimited() != nil
    case 5: position += 4
    default: return false
    }
    return position <= bytes.count
  }
}
