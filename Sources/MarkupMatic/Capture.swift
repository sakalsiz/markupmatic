import AppKit
import ScreenCaptureKit

enum CaptureMode: String, CaseIterable {
  case region = "Screen Snap"
  case previous = "Previous Snapshot Area"
  case timed = "Timed Screen Snap"
  case display = "Fullscreen Snapshot"
  case window = "Window Snapshot"
  case menu = "Menu Snapshot"
}

private final class OverlayPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

private final class RegionView: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  var pick: ((CGRect?) -> Void)?
  var chooseWindow = false
  private var start = CGPoint.zero
  private var region = CGRect.zero
  override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
  override func mouseDown(with event: NSEvent) {
    start = convert(event.locationInWindow, from: nil)
    if chooseWindow { pick?(CGRect(origin: start, size: CGSize(width: 1, height: 1))) }
  }
  override func mouseDragged(with event: NSEvent) {
    region = CGRect(from: start, to: convert(event.locationInWindow, from: nil)).integral
      .intersection(bounds)
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    if !chooseWindow { pick?(region.isEmpty ? nil : region) }
  }
  override func keyDown(with event: NSEvent) { if event.keyCode == 53 { pick?(nil) } }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.withAlphaComponent(0.24).setFill()
    bounds.fill()
    if !region.isEmpty {
      NSGraphicsContext.current?.cgContext.clear(region)
      NSColor.white.setStroke()
      NSBezierPath(rect: region).stroke()
    }
    let scale = window?.backingScaleFactor ?? 1
    let prompt = chooseWindow ? "Click a window" : "Drag to select"
    let text =
      (region.isEmpty ? prompt : "\(Int(region.width*scale)) × \(Int(region.height*scale))")
      + "    ·    Esc to cancel"
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium),
      .foregroundColor: NSColor.white,
    ]
    let dim = (text as NSString).size(withAttributes: attrs)
    let rect = CGRect(x: bounds.midX - dim.width / 2, y: 56, width: dim.width, height: dim.height)
    NSColor.black.withAlphaComponent(0.8).setFill()
    NSBezierPath(roundedRect: rect.padded(12), xRadius: 10, yRadius: 10).fill()
    (text as NSString).draw(in: rect, withAttributes: attrs)
  }
}

@MainActor
final class Capture {
  unowned let app: App
  init(_ app: App) { self.app = app }
  private struct Area {
    let display: CGDirectDisplayID
    let frame: CGRect
    let rect: CGRect
    var valid: Bool { CGDisplayIsActive(display) != 0 && CGDisplayBounds(display) == frame }
  }
  private var last: Area?
  var canRepeat: Bool { last?.valid == true }
  private var panels: [NSPanel] = []
  private var hidden: [NSWindow] = []
  private var busy = false
  private var countdown: Task<Void, Never>?
  private var cancelMonitor: Any?
  private var timerPanel: NSPanel?
  private let timerLabel = NSTextField(labelWithString: "")
  private func showTimer() {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 260, height: 48),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.isReleasedWhenClosed = false
    timerLabel.frame = NSRect(x: 14, y: 14, width: 144, height: 20)
    let button = ActionButton("Cancel") { [weak self] _ in self?.countdown?.cancel() }
    button.frame = NSRect(x: 160, y: 8, width: 90, height: 32)
    panel.contentView?.addSubview(timerLabel)
    panel.contentView?.addSubview(button)
    if let frame = NSScreen.main?.visibleFrame {
      panel.setFrameOrigin(CGPoint(x: frame.midX - 130, y: frame.minY + 16))
    }
    panel.orderFrontRegardless()
    timerPanel = panel
  }
  private var oldKey: NSWindow?

  func start(_ mode: CaptureMode) {
    guard !busy, mode != .previous || canRepeat else {
      NSSound.beep()
      return
    }
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      let alert = NSAlert()
      alert.messageText = "Screen recording access is required for snapshots."
      alert.informativeText =
        "Allow MarkupMatic in System Settings → Privacy & Security → Screen & System Audio Recording, then reopen it. You can still open, paste and edit images."
      alert.runModal()
      return
    }
    busy = true
    oldKey = NSApp.keyWindow
    hidden = app.editors.compactMap(\.window).filter { $0.isVisible }
    for window in hidden { window.orderOut(nil) }
    if mode == .previous, let last {
      take(mode, area: last)
      return
    }
    let pointer = NSEvent.mouseLocation
    let targetScreen =
      NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
      ?? NSScreen.screens.first
    for screen in NSScreen.screens {
      guard
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
      else { continue }
      let id = number.uint32Value
      let frame = CGDisplayBounds(id)
      let onPointer = screen === targetScreen
      if mode == .display || mode == .menu {
        if onPointer {
          take(
            mode,
            area: Area(display: id, frame: frame, rect: CGRect(origin: .zero, size: frame.size)))
          return
        }
        continue
      }
      let panel = OverlayPanel(
        contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.level = .screenSaver
      panel.hasShadow = false
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      let view = RegionView(frame: CGRect(origin: .zero, size: screen.frame.size))
      view.chooseWindow = mode == .window
      view.pick = { [weak self] selection in
        guard let self else { return }
        self.removePanels()
        guard let selection else {
          self.finish()
          return
        }
        self.take(mode, area: Area(display: id, frame: frame, rect: selection))
      }
      panel.contentView = view
      panels.append(panel)
      panel.orderFrontRegardless()
      if onPointer {
        panel.makeKey()
        panel.makeFirstResponder(view)
      }
    }
    if panels.isEmpty { finish() }
  }
  private func removePanels() {
    for panel in panels { panel.orderOut(nil) }
    panels = []
  }
  private func finish() {
    removePanels()
    if let cancelMonitor {
      NSEvent.removeMonitor(cancelMonitor)
      self.cancelMonitor = nil
    }
    timerPanel?.orderOut(nil)
    timerPanel = nil
    countdown = nil
    NSApp.activate(ignoringOtherApps: true)
    for w in hidden { w.orderFront(nil) }
    oldKey?.makeKeyAndOrderFront(nil)
    hidden = []
    oldKey = nil
    busy = false
  }
  private func take(_ mode: CaptureMode, area: Area) {
    let timed = mode == .timed || mode == .menu
    if timed {
      cancelMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
        if e.keyCode == 53 {
          self?.countdown?.cancel()
          return nil
        }
        return e
      }
    }
    countdown = Task { [weak self] in
      guard let self else { return }
      do {
        let delay = max(1, min(30, UserDefaults.standard.integer(forKey: "delay")))
        if timed {
          showTimer()
          for n in (1...delay).reversed() {
            timerLabel.stringValue = "Capturing in \(n)s"
            try await Task.sleep(nanoseconds: 1_000_000_000)
          }
          timerPanel?.orderOut(nil)
        }
        try await Task.sleep(nanoseconds: 170_000_000)
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        guard area.valid,
          let display = content.displays.first(where: { $0.displayID == area.display })
        else { throw ImageError.invalid }
        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        var size = area.rect.size
        if mode == .window {
          let point = area.frame.origin + area.rect.origin
          // WindowServer orders this list front to back. Fail closed if the
          // clicked window is unavailable rather than taking a window behind it.
          let stack =
            CGWindowListCopyWindowInfo(
              [.optionOnScreenOnly, .excludeDesktopElements],
              kCGNullWindowID) as? [[String: Any]]
          guard
            let hit = stack?.first(where: { info in
              guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                let pid = info[kCGWindowOwnerPID as String] as? Int32,
                pid != ProcessInfo.processInfo.processIdentifier,
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
              else { return false }
              return frame.contains(point)
            }), let id = hit[kCGWindowNumber as String] as? CGWindowID,
            let window = content.windows.first(where: { $0.windowID == id })
          else { throw ImageError.invalid }
          filter = SCContentFilter(desktopIndependentWindow: window)
          config.ignoreShadowsSingleWindow = true
          size = window.frame.size
        } else {
          let own = content.applications.filter {
            $0.processID == ProcessInfo.processInfo.processIdentifier
          }
          filter = SCContentFilter(
            display: display, excludingApplications: own, exceptingWindows: [])
          config.sourceRect = area.rect
        }
        config.showsCursor = false
        let factor = CGFloat(filter.pointPixelScale)
        config.width = Int(size.width * factor)
        config.height = Int(size.height * factor)
        try Artwork.check(CGSize(width: config.width, height: config.height))
        try Task.checkCancellation()
        let img = try await SCScreenshotManager.captureImage(
          contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        if mode == .region || mode == .timed { last = area }
        finish()
        app.receive(Artwork(image: img, pixelScale: factor), title: "Screenshot")
      } catch is CancellationError { finish() } catch {
        finish()
        NSAlert(error: error).runModal()
      }
    }
  }
}
