import Foundation

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let vectors = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
let export = vectors["export"] as! String
var failures = 0
for message in vectors["messages"] as! [[String: Any]] {
  let index = message["index"] as! Int
  do {
    let result = try Megolm.decrypt(ciphertext: message["ciphertext"] as! String, sessionExport: export)
    let text = String(decoding: result.plaintext, as: UTF8.self)
    let ok = result.index == UInt32(index) && text.contains("\"hi \(index)\"")
    print(ok ? "ok   \(index)" : "FAIL \(index): \(text)")
    if !ok { failures += 1 }
  } catch {
    print("FAIL \(index): \(error)")
    failures += 1
  }
}
// A tampered message must be rejected.
var bad = Array(Megolm.base64((vectors["messages"] as! [[String: Any]])[0]["ciphertext"] as! String)!)
bad[bad.count - 80] ^= 1
do {
  _ = try Megolm.decrypt(ciphertext: Data(bad).base64EncodedString(), sessionExport: export)
  print("FAIL tampered message decrypted")
  failures += 1
} catch {
  print("ok   tampered rejected (\(error))")
}
exit(failures == 0 ? 0 : 1)
