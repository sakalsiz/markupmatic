import AppKit

#if MARKUPMATIC_GITHUB && MARKUPMATIC_APP_STORE
  #error("A build must have exactly one distribution channel.")
#endif

#if MARKUPMATIC_GITHUB
  import Sparkle
#endif

/// Installed copies can move or share a bundle ID. The build target determines
/// the update provider, even before a store receipt is available.
@MainActor
final class Updates: NSObject {
  enum Channel: String {
    case local = "Local build · Updates disabled"
    case github = "Updates via GitHub Releases"
    case store = "Updates via the Mac App Store"
  }

  #if MARKUPMATIC_GITHUB
    private var controller: SPUStandardUpdaterController?
  #endif

  var channel: Channel {
    #if MARKUPMATIC_APP_STORE
      return .store
    #elseif MARKUPMATIC_GITHUB
      // The unsigned CI handoff contains the same executable, without a feed.
      return Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? .local : .github
    #else
      return .local
    #endif
  }

  func install(in menu: NSMenu) {
    #if MARKUPMATIC_GITHUB
      guard channel == .github else { return }
      let updater = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
      controller = updater
      menu.addItem(
        withTitle: "Check for Updates…",
        action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: ""
      ).target = updater
    #elseif MARKUPMATIC_APP_STORE
      menu.addItem(
        withTitle: "App Store Updates…", action: #selector(openStore), keyEquivalent: ""
      ).target = self
    #endif
  }

  #if MARKUPMATIC_APP_STORE
    @objc private func openStore() {
      NSWorkspace.shared.open(URL(string: "macappstore://showUpdatesPage")!)
    }
  #endif

  /// Like the other settings, changes take effect only on Done.
  func addSettings(to stack: NSStackView) -> () -> Void {
    let label = NSTextField(labelWithString: channel.rawValue)
    label.font = .systemFont(ofSize: 12, weight: .medium)
    label.textColor = .secondaryLabelColor
    stack.addArrangedSubview(label)
    #if MARKUPMATIC_GITHUB
      guard let updater = controller?.updater else { return {} }
      let policy = EditorPicker("GitHub update preference")
      policy.addItems(withTitles: [
        "Check manually", "Notify me of updates", "Install automatically",
      ])
      let current =
        updater.automaticallyChecksForUpdates
        ? (updater.automaticallyDownloadsUpdates ? 2 : 1) : 0
      policy.selectItem(at: current)
      policy.widthAnchor.constraint(equalToConstant: 220).isActive = true
      policy.heightAnchor.constraint(equalToConstant: 32).isActive = true
      stack.addArrangedSubview(policy)
      return {
        let selection = policy.indexOfSelectedItem
        guard selection != current else { return }
        updater.automaticallyChecksForUpdates = selection > 0
        updater.automaticallyDownloadsUpdates = selection == 2
      }
    #else
      return {}
    #endif
  }
}
