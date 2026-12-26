import AppKit

// Drag the running .app itself. An image of the icon or the executable inside
// the bundle won't identify the right app in System Settings.
final class CaptureAppTile: NSButton, NSDraggingSource {
  let applicationURL: URL?
  var arrow: String? { didSet { needsDisplay = true } }
  private var start: CGPoint?
  private let icon: NSImage
  private var iconFrame: CGRect {
    CGRect(x: bounds.midX - 36, y: bounds.midY - 26, width: 72, height: 72)
  }

  init(application: URL) {
    applicationURL = application.isFileURL && application.pathExtension == "app" ? application : nil
    icon = NSApp.applicationIconImage ?? ApplicationIcon.image()
    super.init(frame: .zero)
    isBordered = false
    title = ""
    target = self
    action = #selector(reveal)
    toolTip = "Drag the app into System Settings, or click to show it in Finder."
    setAccessibilityLabel(
      "Show " + application.deletingPathExtension().lastPathComponent + " in Finder")
    setAccessibilityHelp(toolTip)
  }

  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() {
    if canDrag { addCursorRect(bounds, cursor: .openHand) }
  }

  var canDrag: Bool {
    get { applicationURL != nil && isEnabled }
    set {
      isEnabled = applicationURL != nil && newValue
      window?.invalidateCursorRects(for: self)
      needsDisplay = true
    }
  }

  @objc private func reveal() {
    guard canDrag, let applicationURL else { return }
    NSWorkspace.shared.activateFileViewerSelecting([applicationURL])
  }

  override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
  override func mouseUp(with event: NSEvent) {
    defer { start = nil }
    if start != nil, bounds.contains(convert(event.locationInWindow, from: nil)) { reveal() }
  }

  func draggingItem() -> NSDraggingItem? {
    guard canDrag, let applicationURL else { return nil }
    let item = NSDraggingItem(pasteboardWriter: applicationURL as NSURL)
    item.setDraggingFrame(iconFrame, contents: icon)
    return item
  }

  override func mouseDragged(with event: NSEvent) {
    guard let start, (event.locationInWindow - start).length >= 3, let item = draggingItem()
    else { return }
    self.start = nil
    beginDraggingSession(with: [item], event: event, source: self)
  }

  func draggingSession(
    _ session: NSDraggingSession,
    sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    context == .outsideApplication ? [.copy, .link, .generic] : []
  }

  override func draw(_ dirtyRect: NSRect) {
    if canDrag {
      let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 15, yRadius: 15)
      NSColor.labelColor.withAlphaComponent(0.04).setFill()
      card.fill()
      NSColor.secondaryLabelColor.withAlphaComponent(0.5).setStroke()
      card.setLineDash([4, 3], count: 2, phase: 0)
      card.stroke()
      let center = CGPoint(x: bounds.midX, y: 18)
      let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
      if let arrow, let icon = NSImage(systemSymbolName: arrow, accessibilityDescription: nil) {
        EditorChrome.iconLabel("Drag app", image: icon, font: font, ink: .labelColor, at: center)
      } else {
        EditorChrome.label("Drag app", font: font, ink: .labelColor, at: center)
      }
    }
    let rect = canDrag ? iconFrame : iconFrame.offsetBy(dx: 0, dy: -10)
    icon.draw(in: rect)
  }
}

// This panel belongs to MarkupMatic and outlives the one-time macOS prompt.
// Keep it modeless so Settings and the user's unsaved editors remain usable.
final class ScreenRecordingGuide: NSPanel {
  static let menuTitle = "Screen Recording Access…"
  enum Status { case waiting, stillOff, linkFailed, ready }
  private let check: () -> Bool
  private let retry: (CaptureMode) -> Void
  private let openSettings: @MainActor () -> Bool
  private let appName: String
  private let heading = NSTextField(labelWithString: "")
  private let instruction = NSTextField(wrappingLabelWithString: "")
  private let hint = NSTextField(wrappingLabelWithString: "")
  private let tile: CaptureAppTile
  private lazy var cancelButton = ActionButton("Not Now") { [weak self] _ in self?.close() }
  private lazy var secondary = ActionButton("Check Again") { [weak self] _ in
    self?.secondaryAction()
  }
  private lazy var primary = ActionButton("Open System Settings", style: .primary) {
    [weak self] _ in self?.primaryAction()
  }
  private var timer: Timer?
  private var lastSettingsFrame: CGRect?
  private var mode: CaptureMode?
  private var needsRecheck = false
  private(set) var status = Status.waiting

  init(
    check: @escaping () -> Bool,
    openSettings: @escaping @MainActor () -> Bool = { ScreenRecordingSettings.open() },
    retry: @escaping (CaptureMode) -> Void
  ) {
    self.check = check
    self.retry = retry
    self.openSettings = openSettings
    let application = Bundle.main.bundleURL
    tile = CaptureAppTile(application: application)
    appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "MarkupMatic"
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 472, height: 184),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    title = "Screen Recording"
    titlebarAppearsTransparent = true
    isMovableByWindowBackground = true
    isReleasedWhenClosed = false
    isFloatingPanel = true
    hidesOnDeactivate = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    heading.font = .systemFont(ofSize: 18, weight: .semibold)
    instruction.font = .systemFont(ofSize: 13)
    hint.font = .systemFont(ofSize: 12)
    hint.textColor = .secondaryLabelColor
    tile.frame = CGRect(x: 18, y: 63, width: 100, height: 112)
    heading.frame = CGRect(x: 136, y: 149, width: 320, height: 24)
    instruction.frame = CGRect(x: 136, y: 96, width: 320, height: 49)
    hint.frame = CGRect(x: 136, y: 60, width: 320, height: 34)
    cancelButton.frame = CGRect(x: 16, y: 14, width: 88, height: 34)
    secondary.frame = CGRect(x: 110, y: 14, width: 162, height: 34)
    primary.frame = CGRect(x: 276, y: 14, width: 180, height: 34)
    primary.keyEquivalent = "\r"
    for view in [tile, heading, instruction, hint, cancelButton, secondary, primary] {
      contentView?.addSubview(view)
    }
    defaultButtonCell = primary.cell as? NSButtonCell
  }

  override func cancelOperation(_ sender: Any?) { close() }
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown,
      navigateButtons([primary, tile, cancelButton, secondary], with: event)
    {
      return
    }
    super.sendEvent(event)
  }

  override func close() {
    timer?.invalidate()
    timer = nil
    mode = nil
    lastSettingsFrame = nil
    tile.arrow = nil
    super.close()
  }

  func present(for mode: CaptureMode?, declined: Bool) {
    configure(for: mode, declined: declined)
    makeFirstResponder(nil)
    defaultButtonCell = primary.cell as? NSButtonCell
    if !isVisible, let screen = NSApp.mainWindow?.screen ?? NSScreen.main {
      setFrameOrigin(
        ScreenRecordingSettings.origin(for: frame.size, near: nil, in: screen.visibleFrame))
    }
    if NSApp.isActive { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
    followSettings()
    if timer == nil {
      let timer = Timer.scheduledTimer(
        timeInterval: 0.8, target: self, selector: #selector(tick),
        userInfo: nil, repeats: true)
      timer.tolerance = 0.15
      self.timer = timer
    }
  }

  func configure(for mode: CaptureMode?, declined: Bool) {
    self.mode = mode
    // ScreenCaptureKit can decline despite a cached positive preflight. Keep
    // the restart advice until the user retries or the permission changes.
    needsRecheck = declined && check()
    update(declined ? .stillOff : (check() ? .ready : .waiting))
  }

  @objc private func tick() {
    guard isVisible, !NSApp.isHidden else { return }
    followSettings()
    refreshAccess()
  }

  func refreshAccess() {
    let allowed = check()
    if !allowed { needsRecheck = false }
    if allowed && !needsRecheck && status != .ready { update(.ready) }
    if !allowed && status == .ready { update(.waiting) }
  }

  private func followSettings() {
    guard let settings = ScreenRecordingSettings.frontWindow(), settings != lastSettingsFrame,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(settings.center) })
    else { return }
    lastSettingsFrame = settings
    setFrameOrigin(
      ScreenRecordingSettings.origin(for: frame.size, near: settings, in: screen.visibleFrame))
    tile.arrow = ScreenRecordingSettings.arrow(from: frame, to: settings)
  }

  private func update(_ next: Status) {
    status = next
    let ready = next == .ready
    tile.canDrag = !ready
    cancelButton.isHidden = ready && mode == nil
    if let button = firstResponder as? NSButton, button.isHidden || !button.isEnabled {
      makeFirstResponder(primary)
      defaultButtonCell = primary.cell as? NSButtonCell
    }
    let open = "Open System Settings"
    for (button, label) in [
      (primary, ready ? mode?.rawValue ?? "Done" : open),
      (secondary, ready ? open : "Check Again"),
      (cancelButton, ready ? "Close" : "Not Now"),
    ] {
      button.title = label
      button.toolTip = label
      button.setAccessibilityLabel(label)
    }
    if ready {
      heading.stringValue = "Screenshots are enabled"
      instruction.stringValue =
        appName + " has screen recording access. You can take a screenshot when you’re ready."
      hint.stringValue = "Snapshots capture still images only. No audio is recorded."
      return
    }
    heading.stringValue = "Allow screenshots"
    instruction.stringValue =
      "Turn on " + appName
      + " in Privacy & Security → Screen & System Audio Recording.\nMarkupMatic takes still images without audio."
    switch next {
    case .waiting:
      hint.stringValue =
        tile.canDrag
        ? "If the app is missing, drag this icon into the top list or click the + button below it."
        : "Click the + button below the top list to add the app."
    case .stillOff:
      heading.stringValue = "Access isn’t available yet"
      hint.stringValue = "If it’s already on, save your work, then quit and reopen this app."
    case .linkFailed:
      hint.stringValue = "Open System Settings from the Apple menu and follow the path above."
    case .ready: break
    }
  }

  private func openPane() {
    lastSettingsFrame = nil
    if !openSettings() {
      needsRecheck = true
      update(.linkFailed)
    }
  }
  func secondaryAction() {
    if status == .ready {
      openPane()
    } else {
      needsRecheck = false
      update(check() ? .ready : .stillOff)
    }
  }
  func primaryAction() {
    guard status == .ready else {
      openPane()
      return
    }
    guard check() else {
      update(.waiting)
      return
    }
    if let mode { retry(mode) } else { close() }
  }
}
