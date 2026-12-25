// Invoked only for direct downloads. Use Sparkle's own signing format and
// independently verify the archive against the public key shipped in the app.
import CryptoKit
import Foundation

let releases = "https://github.com/sakalsiz/markupmatic/releases"
let keyAccount = "com.sakalsiz.markupmatic"
let environment = ProcessInfo.processInfo.environment

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

func publicKey() throws -> Data {
  let value = try String(contentsOfFile: "Resources/SparklePublicKey.txt", encoding: .utf8)
  guard let key = Data(base64Encoded: value.trimmingCharacters(in: .whitespacesAndNewlines)),
    key.count == 32
  else { fail("Configure a Sparkle public key before signing a release.") }
  return key
}

func configuration(key: Data) throws -> [String: Any] {
  let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/Info.plist"))
  guard
    var info = try PropertyListSerialization.propertyList(from: data, format: nil)
      as? [String: Any],
    info["CFBundleIdentifier"] as? String == keyAccount
  else { fail("Unexpected app identifier.") }
  info["SUFeedURL"] = releases + "/latest/download/appcast.xml"
  info["SUPublicEDKey"] = key.base64EncodedString()
  info["SUVerifyUpdateBeforeExtraction"] = true
  info["SURequireSignedFeed"] = true
  info["SURequireFeedBundleIdentifier"] = true
  info["SUSignedFeedFailureExpirationInterval"] = 0
  // Keep the standard opt-in prompt for automatic checks and downloads.
  return info
}

struct Signer {
  let tool: URL
  let secret: String?

  @discardableResult
  func run(_ args: [String]) throws -> String {
    let process = Process()
    let output = Pipe()
    let input = Pipe()
    process.executableURL = tool
    // Never pass the signing key on the command line or echo tool diagnostics.
    process.environment = environment.filter { $0.key != "SPARKLE_PRIVATE_KEY" }
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.standardInput = input
    process.arguments =
      (secret == nil ? ["--account", keyAccount] : ["--ed-key-file", "-"]) + args
    try process.run()
    if let secret { input.fileHandleForWriting.write(Data((secret + "\n").utf8)) }
    input.fileHandleForWriting.closeFile()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { fail("Sparkle signing or verification failed.") }
    return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

func sign(in directory: URL, info: [String: Any], signer: Signer) throws {
  guard let version = info["CFBundleShortVersionString"] as? String,
    let identifier = info["CFBundleIdentifier"] as? String,
    let build = info["CFBundleVersion"] as? String,
    let minimum = info["LSMinimumSystemVersion"] as? String,
    let encoded = info["SUPublicEDKey"] as? String, let key = Data(base64Encoded: encoded),
    version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
    build.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil,
    minimum.range(of: #"^[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil
  else { fail("Invalid release metadata.") }
  let name = "MarkupMatic-\(version)-arm64.dmg"
  let archive = directory.appendingPathComponent(name)
  let bytes = try Data(contentsOf: archive, options: .mappedIfSafe)
  let signature = try signer.run(["-p", archive.path])
  let verifier = try Curve25519.Signing.PublicKey(rawRepresentation: key)
  guard !bytes.isEmpty, let raw = Data(base64Encoded: signature),
    verifier.isValidSignature(raw, for: bytes)
  else { fail("The update signature does not match the app's pinned public key.") }
  let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
      <channel>
        <title>MarkupMatic</title>
        <sparkle:bundleIdentifier>\(identifier)</sparkle:bundleIdentifier>
        <item>
          <title>MarkupMatic \(version)</title>
          <sparkle:version>\(build)</sparkle:version>
          <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
          <sparkle:minimumSystemVersion>\(minimum)</sparkle:minimumSystemVersion>
          <enclosure url="\(releases)/download/v\(version)/\(name)" type="application/octet-stream"
            length="\(bytes.count)" sparkle:edSignature="\(signature)" />
        </item>
      </channel>
    </rss>

    """
  let feed = directory.appendingPathComponent("appcast.xml")
  try Data(xml.utf8).write(to: feed, options: .atomic)
  try signer.run([feed.path])
  try signer.run(["--verify", feed.path])

  let files = [name, "MarkupMatic-\(version)-arm64.zip", "appcast.xml"]
  let manifest = try files.map { filename in
    let data = try Data(contentsOf: directory.appendingPathComponent(filename))
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    return "\(digest)  \(filename)\n"
  }.joined()
  try Data(manifest.utf8).write(
    to: directory.appendingPathComponent("SHA256SUMS.txt"), options: .atomic)
}

let args = CommandLine.arguments
guard args.count >= 3 else { fail("Expected configure, sign or test and an output path.") }
let destination = URL(fileURLWithPath: args[2])
switch args[1] {
case "configure":
  let info = try configuration(key: publicKey())
  try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    .write(to: destination, options: .atomic)
case "sign" where args.count == 4:
  let secret = environment["SPARKLE_PRIVATE_KEY"]
  if environment["GITHUB_ACTIONS"] == "true" && (secret ?? "").isEmpty {
    fail("Missing protected release signing key.")
  }
  let signer = Signer(tool: URL(fileURLWithPath: args[3]), secret: secret)
  try sign(in: destination, info: configuration(key: publicKey()), signer: signer)
case "test" where args.count == 4:
  // Exercise the real signer without reading Keychain or production keys.
  let key = Curve25519.Signing.PrivateKey()
  var info = try configuration(key: key.publicKey.rawRepresentation)
  info["CFBundleIdentifier"] = keyAccount + ".feed-check"
  let signer = Signer(
    tool: URL(fileURLWithPath: args[3]), secret: key.rawRepresentation.base64EncodedString())
  try sign(in: destination, info: info, signer: signer)
  info["CFBundleVersion"] = "0"
  info["CFBundleShortVersionString"] = "0.0.0"
  info.removeValue(forKey: "SUFeedURL")
  info["SUEnableAutomaticChecks"] = false
  try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    .write(to: destination.appendingPathComponent("Probe.plist"), options: .atomic)
default: fail("Invalid update feed command.")
}
