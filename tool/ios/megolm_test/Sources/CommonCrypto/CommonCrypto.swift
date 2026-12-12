import _CryptoExtras
import Crypto
import Foundation

// Just enough of CommonCrypto for Megolm.swift: AES-256-CBC decrypt with
// PKCS7 padding.
public typealias CCOperation = UInt32
public typealias CCAlgorithm = UInt32
public typealias CCOptions = UInt32
public let kCCDecrypt = 1
public let kCCAlgorithmAES = 0
public let kCCOptionPKCS7Padding = 1
public let kCCBlockSizeAES128 = 16
public let kCCSuccess: Int32 = 0

public func CCCrypt(
  _ op: CCOperation, _ alg: CCAlgorithm, _ options: CCOptions,
  _ key: [UInt8], _ keyLength: Int, _ iv: [UInt8],
  _ dataIn: [UInt8], _ dataInLength: Int,
  _ dataOut: inout [UInt8], _ dataOutAvailable: Int, _ dataOutMoved: inout Int
) -> Int32 {
  guard op == CCOperation(kCCDecrypt), options == CCOptions(kCCOptionPKCS7Padding) else { return -1 }
  do {
    let plain = try AES._CBC.decrypt(
      Data(dataIn), using: SymmetricKey(data: key), iv: try AES._CBC.IV(ivBytes: iv))
    dataOut.replaceSubrange(0..<plain.count, with: plain)
    dataOutMoved = plain.count
    return kCCSuccess
  } catch {
    return -2
  }
}
