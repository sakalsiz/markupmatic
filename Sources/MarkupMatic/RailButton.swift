import AppKit

/// Icons are drawn on a 24-point grid with a common stroke and optical center.
enum RailIcon: Equatable {
  case tool(Tool)
  case stamp(Stamp, colored: Bool)
  case swatch(Int)
  case weight(CGFloat)
  case custom, back, pin

  func draw(in box: CGRect, ink: NSColor) {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let t = NSAffineTransform()
    t.translateX(by: floor(box.midX) - 12, yBy: floor(box.midY) - 12)
    t.concat()
    ink.set()
    func path(_ points: [(CGFloat, CGFloat)], stroke: CGFloat? = nil) {
      let p = NSBezierPath()
      for (i, v) in points.enumerated() {
        let point = CGPoint(x: v.0, y: v.1)
        if i == 0 { p.move(to: point) } else { p.line(to: point) }
      }
      if let stroke {
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.lineWidth = stroke
        p.stroke()
      } else {
        p.close()
        p.fill()
      }
    }
    func ring(_ r: CGFloat, _ color: NSColor, _ width: CGFloat? = nil) {
      let p = NSBezierPath(ovalIn: CGRect(origin: CGPoint(x: 12, y: 12), size: .zero).padded(r))
      color.set()
      if let width {
        p.lineWidth = width
        p.stroke()
      } else {
        p.fill()
      }
    }
    func letter(_ text: String, center: CGPoint, font: NSFont, color: NSColor) {
      let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
      let size = (text as NSString).size(withAttributes: attrs)
      (text as NSString).draw(
        at: center - CGPoint(x: size.width / 2, y: size.height / 2), withAttributes: attrs)
    }
    switch self {
    case .tool(.arrow):
      Mark(tool: .arrow, a: CGPoint(x: 22.6, y: 1.5), b: CGPoint(x: 1, y: 23), width: 1.75).path
        .fill()
    case .tool(.text):
      let font = NSFont(name: "HelveticaNeue-Bold", size: 32) ?? NSFont.boldSystemFont(ofSize: 31)
      letter("a", center: CGPoint(x: 12, y: 9), font: font, color: ink)
    case .tool(.rectangle), .tool(.rounded), .tool(.ellipse):
      let r = CGRect(x: 2.5, y: 4, width: 19, height: 16)
      let radius: CGFloat = self == .tool(.rounded) ? 5 : 0.9
      let p =
        self == .tool(.ellipse)
        ? NSBezierPath(ovalIn: r)
        : NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
      p.lineWidth = 3.1
      p.stroke()
    case .tool(.line):
      path([(3, 21), (21, 3)], stroke: 3.3)
    case .tool(.marker), .tool(.highlight):
      let highlight = self == .tool(.highlight)
      path([(5, 13), (16, 2), (17.5, 1.5), (22.5, 6.5), (22, 8), (11, 19)])
      path([(4, 14), (10, 20), (6.5, 21), (3, 17.5)])
      if highlight {
        path([(2.5, 18.5), (5.5, 21.5), (4, 23), (0, 23)])
        path([(10, 22), (22, 22)], stroke: 2.2)
      } else {
        path([(2, 19), (5, 22), (1, 23)])
      }
    case .tool(.stamp), .stamp:
      let stamp: Stamp
      let color: NSColor
      if case .stamp(let chosen, let colored) = self {
        stamp = chosen
        color = colored ? chosen.color : ink
      } else {
        stamp = .rejected
        color = ink
      }
      color.set()
      path([(7, 7.5), (3.7, 7.5), (0, 12), (3.7, 16.5), (7, 16.5)])
      let p = NSBezierPath(ovalIn: CGRect(x: 6.5, y: 4.25, width: 15.5, height: 15.5))
      p.lineWidth = 2.7
      p.stroke()
      if stamp == .approved {
        path([(10.5, 12.1), (13.2, 14.7), (18, 9.5)], stroke: 2.1)
      } else {
        stamp.drawSymbol(at: CGPoint(x: 14.25, y: 12), radius: 10.5, ink: color)
      }
    case .tool(.mosaic):
      for y in 0..<4 {
        for x in 0..<4 {
          (ink.withAlphaComponent(ink.alphaComponent * ((x + y).isMultiple(of: 2) ? 1 : 0.35)))
            .setFill()
          CGRect(x: 2 + x * 5, y: 2 + y * 5, width: 5, height: 5).fill()
        }
      }
    case .tool(.crop):
      path([(4, 0.5), (7, 0.5), (7, 17), (23.5, 17), (23.5, 20), (4, 20)])
      path([(8.5, 4), (20, 4), (20, 15.5), (17, 15.5), (17, 7), (8.5, 7)])
      CGRect(x: 0.5, y: 4, width: 3.5, height: 3).fill()
      CGRect(x: 17, y: 20, width: 3, height: 3.5).fill()
    case .swatch, .weight, .custom:
      ring(12.5, .black.withAlphaComponent(0.26))
      ring(11.8, NSColor(white: 0.8, alpha: 1))
      ring(10.5, .white)
      switch self {
      case .swatch(let rgb):
        ring(7.9, NSColor(rgb: rgb))
        ring(7.9, .black.withAlphaComponent(0.16), 0.6)
      case .weight(let n):
        NSColor(rgb: 0x39393d).setStroke()
        let width = min(10, max(1, n * 0.58))
        let inset = 6.4 + width * 0.25
        path([(inset, 24 - inset), (24 - inset, inset)], stroke: width)
      default:
        for i in 0..<60 {
          let wedge = NSBezierPath()
          wedge.move(to: NSPoint(x: 12, y: 12))
          wedge.appendArc(
            withCenter: NSPoint(x: 12, y: 12), radius: 8.5, startAngle: CGFloat(i * 6),
            endAngle: CGFloat(i * 6 + 7))
          NSColor(hue: CGFloat(i) / 60, saturation: 0.9, brightness: 0.95, alpha: 1).setFill()
          wedge.fill()
        }
      }
    case .back:
      path([(11, 5), (4, 12), (11, 19)], stroke: 2.6)
      path([(5, 12), (21, 12)], stroke: 2.6)
    case .pin:
      path([(8, 15), (2, 21)], stroke: 2)
      path([
        (5, 11), (9, 10), (15, 4), (14, 2), (15, 1), (23, 9), (22, 10), (20, 9), (14, 15), (13, 19),
      ])
    }
  }
}

final class RailButton: NSButton {
  override var isFlipped: Bool { true }
  var icon: RailIcon { didSet { if oldValue != icon { needsDisplay = true } } }
  var active = false {
    didSet {
      if oldValue != active {
        setAccessibilityValue(active ? 1 : 0)
        needsDisplay = true
      }
    }
  }
  var disclosure = false
  private var hovered = false { didSet { needsDisplay = true } }
  private var tracking: NSTrackingArea?
  private let run: () -> Void

  init(_ label: String, icon: RailIcon, run: @escaping () -> Void) {
    self.icon = icon
    self.run = run
    super.init(frame: .zero)
    title = ""
    toolTip = label
    setAccessibilityLabel(label)
    isBordered = false
    refusesFirstResponder = true
    target = self
    action = #selector(activateTool)
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func activateTool() { run() }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let next = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
      owner: self)
    addTrackingArea(next)
    tracking = next
  }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func viewDidHide() { hovered = false }

  override func draw(_ dirtyRect: NSRect) {
    let plate = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
    let over = isEnabled && (hovered || isHighlighted)
    if active {
      let from = NSColor(rgb: isHighlighted ? 0xd54332 : 0xef604b)
      let to = NSColor(rgb: isHighlighted ? 0xc93f2e : 0xde412e)
      NSGradient(starting: from, ending: to)?.draw(in: plate, angle: 90)
      NSColor.white.withAlphaComponent(0.16).setStroke()
      plate.lineWidth = 1
      plate.stroke()
    } else if over {
      NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.17 : 0.09).setFill()
      plate.fill()
    }
    let ink: NSColor =
      active ? .white : .labelColor.withAlphaComponent(isEnabled ? (over ? 0.97 : 0.72) : 0.28)
    icon.draw(in: bounds, ink: ink)
    if disclosure {
      let corner = CGPoint(x: bounds.maxX - 5, y: bounds.maxY - 5)
      let p = NSBezierPath()
      p.move(to: corner)
      p.line(to: corner - CGPoint(x: 5, y: 0))
      p.line(to: corner - CGPoint(x: 0, y: 5))
      ink.withAlphaComponent(active ? 0.95 : 0.5).setFill()
      p.fill()
    }
  }
}
