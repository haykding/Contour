import CryptoKit
import Foundation

// Confirm that the archive can be verified by the actual embedded public key.
let args = CommandLine.arguments
if args.count == 4 && args[1] == "config" {
    guard let feed = URLComponents(string: args[2]), feed.scheme == "https",
          feed.host?.isEmpty == false, feed.path.hasSuffix("/appcast.xml"),
          feed.user == nil, feed.password == nil, feed.query == nil, feed.fragment == nil,
          feed.url?.absoluteString == args[2],
          let key = Data(base64Encoded: args[3]), key.count == 32,
          key.base64EncodedString() == args[3] else {
        fputs("Set both CONTOUR_FEED (HTTPS URL ending in /appcast.xml) and CONTOUR_PUBLIC_KEY (base64 Ed25519 public key), or omit both.\n", stderr)
        exit(2)
    }
} else if args.count == 3 && args[1] == "fixture" {
    let key = Curve25519.Signing.PrivateKey()
    let path = args[2]
    guard !FileManager.default.fileExists(atPath: path),
          FileManager.default.createFile(atPath: path, contents: key.rawRepresentation.base64EncodedData(),
                                         attributes: [.posixPermissions: 0o600]) else { exit(1) }
    print(key.publicKey.rawRepresentation.base64EncodedString())
} else {
    guard args.count == 4, let bytes = Data(base64Encoded: args[1]),
          let signature = Data(base64Encoded: args[2]) else { exit(2) }
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
    let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
    guard key.isValidSignature(signature, for: archive) else {
        print("Archive signature does not match the app's SUPublicEDKey.")
        exit(1)
    }
}
