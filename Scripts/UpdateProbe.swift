// A disposable older host for the framework packaged in the preview ZIP.
// Sparkle's information-only check neither offers nor installs the update.
import AppKit
import Sparkle

@main
@MainActor
final class UpdateProbe: NSObject, SPUUpdaterDelegate {
  var found: String?
  var failure: NSError?

  static func main() throws {
    _ = NSApplication.shared
    let probe = UpdateProbe()
    let controller = SPUStandardUpdaterController(
      startingUpdater: false, updaterDelegate: probe, userDriverDelegate: nil)
    defer { withExtendedLifetime(controller) {} }
    try controller.updater.start()
    controller.updater.checkForUpdateInformation()
    let end = Date(timeIntervalSinceNow: 12)
    while probe.found == nil && probe.failure == nil && Date() < end {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    if CommandLine.arguments.last == "reject" {
      let reason = probe.failure?.userInfo[NSUnderlyingErrorKey] as? NSError
      guard reason?.domain == SUSparkleErrorDomain,
        reason?.code == Int(SUError.validationError.rawValue)
      else {
        print("Expected an update feed signature failure.")
        exit(1)
      }
      print("Sparkle rejected the altered update feed.")
    } else {
      guard let version = probe.found, version == CommandLine.arguments.last else {
        print(probe.failure?.localizedDescription ?? "Missing or unexpected update.")
        exit(1)
      }
      print("Sparkle found signed build \(version).")
    }
  }

  func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    found = item.versionString
  }

  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    failure = error as NSError
  }
}
