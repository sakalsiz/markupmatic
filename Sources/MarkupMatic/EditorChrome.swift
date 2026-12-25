import AppKit

/// The editor draws the faces of its controls. AppKit still handles tracking,
/// keyboard navigation, accessibility, menus and actions.
@MainActor
enum EditorChrome {
  enum Segment { case single, leading, trailing }
  enum Style { case regular, primary, discard }

  static func accent(_ path: NSBezierPath, pressed: Bool = false) {
    let top = NSColor(rgb: pressed ? 0xd9392d : 0xf96047)
    let bottom = NSColor(rgb: pressed ? 0xbc2929 : 0xd83631)
    NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: 90)
  }

  static func shape(_ bounds: CGRect, segment: Segment = .single, radius: CGFloat = 10)
    -> NSBezierPath
  {
    var rect = bounds.insetBy(dx: 2, dy: 2)
    if segment != .single {
      // The adjoining half clips the inner corners of a split button.
      if segment == .trailing { rect.origin.x -= radius + 2 }
      rect.size.width += radius + 2
    }
    return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
  }

  @discardableResult
  static func plate(
    _ bounds: CGRect, segment: Segment = .single, style: Style = .regular,
    enabled: Bool = true, hover: Bool = false, pressed: Bool = false, radius: CGFloat = 10
  ) -> NSColor {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    bounds.clip()
    let path = shape(bounds, segment: segment, radius: radius)
    let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let primary = enabled && style == .primary
    let hot = enabled && (hover || pressed)
    if !pressed {
      NSColor.black.withAlphaComponent(dark ? 0.23 : 0.09).setFill()
      let base = NSAffineTransform()
      base.translateX(by: 0, yBy: 1)
      base.transform(path).fill()
    }
    if primary {
      accent(path, pressed: pressed)
    } else {
      let top = NSColor(rgb: dark ? 0x505054 : 0xffffff)
      let bottom = NSColor(rgb: dark ? 0x414145 : 0xededf1)
      NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: 90)
    }
    if hot && !(primary && pressed) {
      let tint: NSColor = pressed ? .black : (primary || dark ? .white : .black)
      tint.withAlphaComponent(pressed ? 0.13 : (dark || primary ? 0.09 : 0.05)).setFill()
      path.fill()
    }
    let rim: NSColor = dark || primary ? .white : .black
    rim.withAlphaComponent(primary ? 0.24 : 0.13).setStroke()
    path.lineWidth = 0.75
    path.stroke()
    if segment == .trailing {
      rim.withAlphaComponent(primary ? 0.4 : 0.2).setFill()
      CGRect(x: bounds.minX, y: bounds.minY + 8, width: 1, height: bounds.height - 16).fill()
    }
    if !enabled { return .disabledControlTextColor }
    if primary { return .white }
    if hot && style == .discard { return .systemRed }
    return .labelColor.withAlphaComponent(hot ? 1 : 0.89)
  }

  static func symbol(_ icon: NSImage?, at center: CGPoint, size: CGFloat, ink: NSColor) {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
      .applying(.init(paletteColors: [ink]))
    guard let image = icon?.withSymbolConfiguration(config) else { return }
    let rect = CGRect(
      x: center.x - image.size.width / 2, y: center.y - image.size.height / 2,
      width: image.size.width, height: image.size.height)
    image.draw(
      in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
      hints: nil)
  }

  static func label(_ title: String, font: NSFont, ink: NSColor, at center: CGPoint) {
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
    let size = (title as NSString).size(withAttributes: attributes)
    let point = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
    (title as NSString).draw(at: point, withAttributes: attributes)
  }

  static func iconLabel(
    _ title: String, image: NSImage?, font: NSFont, ink: NSColor, at center: CGPoint,
    capture: Bool = false
  ) {
    let width = (title as NSString).size(withAttributes: [.font: font]).width
    let target = center - CGPoint(x: width / 2 + 4, y: 0)
    symbol(image, at: target, size: capture ? 15 : 11, ink: ink)
    if capture {
      ink.setFill()
      NSBezierPath(ovalIn: CGRect(origin: target, size: .zero).padded(2.5)).fill()
    }
    label(title, font: font, ink: ink, at: center + CGPoint(x: 11, y: 0))
  }
}

final class ActionButton: NSButton {
  let run: (NSButton) -> Void
  private let segment: EditorChrome.Segment
  private let style: EditorChrome.Style
  private var hovered = false { didSet { needsDisplay = true } }
  override var isFlipped: Bool { true }

  init(
    _ label: String, _ symbol: String? = nil, showTitle: Bool = false,
    style: EditorChrome.Style = .regular, segment: EditorChrome.Segment = .single,
    run: @escaping (NSButton) -> Void
  ) {
    self.run = run
    self.segment = segment
    self.style = style
    super.init(frame: .zero)
    target = self
    action = #selector(performClickAction)
    title = label
    toolTip = label
    setAccessibilityLabel(label)
    if let symbol, let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
      image = icon
      imagePosition = showTitle ? .imageLeading : .imageOnly
    }
    font = .systemFont(ofSize: segment == .leading && showTitle ? 13 : 12, weight: .semibold)
    isBordered = false
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func performClickAction() { run(self) }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func viewDidHide() { hovered = false }
  override func drawFocusRingMask() { EditorChrome.shape(bounds).fill() }
  override func draw(_ dirtyRect: NSRect) {
    let ink = EditorChrome.plate(
      bounds, segment: segment, style: style, enabled: isEnabled, hover: hovered,
      pressed: isHighlighted, radius: style == .primary && segment != .single ? 16 : 10)
    let center = bounds.center + CGPoint(x: 0, y: isHighlighted ? 1 : 0)
    guard let font else { return }
    switch imagePosition {
    case .imageOnly:
      EditorChrome.symbol(image, at: center, size: style == .primary ? 11 : 14, ink: ink)
    case .imageLeading:
      EditorChrome.iconLabel(
        title, image: image, font: font, ink: ink, at: center,
        capture: segment == .leading && style == .primary)
    default:
      EditorChrome.label(title, font: font, ink: ink, at: center)
    }
  }
}

final class EditorPicker: NSPopUpButton {
  private let icon: NSImage?
  private let arrow = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
  private var hovered = false { didSet { needsDisplay = true } }
  override var isFlipped: Bool { true }

  init(_ label: String, symbol: String? = nil) {
    icon = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    super.init(frame: .zero, pullsDown: false)
    isBordered = false
    toolTip = label
    setAccessibilityLabel(label)
    font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func drawFocusRingMask() { EditorChrome.shape(bounds).fill() }
  override func draw(_ dirtyRect: NSRect) {
    let ink = EditorChrome.plate(bounds, enabled: isEnabled, hover: hovered, pressed: isHighlighted)
    let y = bounds.midY
    EditorChrome.symbol(icon, at: CGPoint(x: 19, y: y), size: 11, ink: ink)
    let x = bounds.midX + (icon == nil ? -7 : 1)
    if let title = titleOfSelectedItem, let font {
      EditorChrome.label(title, font: font, ink: ink, at: CGPoint(x: x, y: y))
    }
    EditorChrome.symbol(arrow, at: CGPoint(x: bounds.maxX - 16, y: y), size: 9, ink: ink)
  }
}
