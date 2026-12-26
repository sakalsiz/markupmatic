import AppKit

enum ScreenRecordingSettings {
  // If a future release stops accepting a link, the guide also gives the
  // full path through Privacy & Security.
  @MainActor static func open() -> Bool {
    for pane in ["com.apple.settings.PrivacySecurity.extension", "com.apple.preference.security"] {
      if let url = URL(string: "x-apple.systempreferences:" + pane + "?Privacy_ScreenCapture"),
        NSWorkspace.shared.open(url)
      {
        return true
      }
    }
    return false
  }

  // Window bounds are available before screen recording is enabled. No
  // Accessibility permission or screen pixels are needed to place the guide.
  @MainActor static func frontWindow() -> CGRect? {
    guard let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == "com.apple.systempreferences",
      let primary = NSScreen.screens.first,
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    for entry in windows {
      guard entry[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
        entry[kCGWindowLayer as String] as? Int == 0,
        let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: bounds),
        frame.width >= 440, frame.height >= 320
      else { continue }
      // Quartz starts at the primary display's top left, AppKit at its bottom left.
      return desktopFrame(for: frame, primaryTop: primary.frame.maxY)
    }
    return nil
  }

  static func desktopFrame(for bounds: CGRect, primaryTop: CGFloat) -> CGRect {
    CGRect(
      x: bounds.minX, y: primaryTop - bounds.maxY,
      width: bounds.width, height: bounds.height)
  }

  static func arrow(from guide: CGRect, to settings: CGRect) -> String {
    if guide.maxY <= settings.minY { return "arrow.up" }
    if guide.minY >= settings.maxY { return "arrow.down" }
    if guide.maxX <= settings.minX { return "arrow.right" }
    if guide.minX >= settings.maxX { return "arrow.left" }
    return "arrow.up.right"
  }

  static func origin(for size: CGSize, near settings: CGRect?, in visible: CGRect) -> CGPoint {
    let gap: CGFloat = 12
    let area = visible.insetBy(dx: gap, dy: gap)
    func fit(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(
        x: max(area.minX, min(x.rounded(), area.maxX - size.width)),
        y: max(area.minY, min(y.rounded(), area.maxY - size.height)))
    }
    guard let settings else {
      return fit(visible.midX - size.width / 2, visible.minY + visible.height * 0.08)
    }
    let x = settings.midX - size.width / 2
    let y = settings.midY - size.height / 2
    // Prefer the space below Settings. On a laptop the sides may be clearer.
    let candidates = [
      fit(x, settings.minY - gap - size.height),
      fit(settings.maxX + gap, y),
      fit(settings.minX - gap - size.width, y),
      fit(x, settings.maxY + gap),
    ]
    for point in candidates where !CGRect(origin: point, size: size).intersects(settings) {
      return point
    }
    // With Settings maximized, keep its switches on the right accessible.
    return fit(area.minX, area.minY)
  }
}
