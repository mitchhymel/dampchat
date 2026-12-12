// swift-tools-version:5.9
// Runs ios/NotificationService/Megolm.swift on Linux against vectors made
// with vodozemac (make_vectors.py). See run.sh.
import PackageDescription

let package = Package(
  name: "MegolmTest",
  dependencies: [
    .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"4.0.0")
  ],
  targets: [
    // Linux stand-ins for Apple's CryptoKit and CommonCrypto.
    .target(name: "CryptoKit", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
    .target(
      name: "CommonCrypto",
      dependencies: [.product(name: "_CryptoExtras", package: "swift-crypto")]),
    .executableTarget(name: "MegolmTest", dependencies: ["CryptoKit", "CommonCrypto"]),
  ]
)
