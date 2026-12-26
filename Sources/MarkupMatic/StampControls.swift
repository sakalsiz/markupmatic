import AppKit

// The badge and caption scale with the image. The controls live in view points
// so their drawing, cursor feedback and hit targets agree at any zoom.
struct StampControls {
  enum Handle { case pointer, addCaption, removeCaption }

  static let initialPointer = CGPoint(x: -1, y: 0)
  private let blue = NSColor(rgb: 0x19b1e5)
  private let pointerHitRadius: CGFloat = 11
  private let closeHitRadius: CGFloat = 10
  let center: CGPoint
  let radius: CGFloat
  let pointer: CGPoint
  let hasPointer: Bool
  private let side: CGFloat
  private let caption: CGRect?
  let captionButton: CGPoint

  init(mark: Mark, scale: CGFloat, offset: CGPoint) {
    center = offset + mark.a * scale
    radius = max(24, mark.radius * scale * 2.25 + 10)
    hasPointer = mark.stampAxis != nil
    pointer = center + (mark.stampAxis ?? Self.initialPointer) * radius
    side = mark.captionOnLeft ? -1 : 1
    if mark.text.isEmpty {
      caption = nil
      captionButton = center + CGPoint(x: side * (radius + 10), y: 0)
    } else {
      let box = mark.caption.applying(
        CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset.x, ty: offset.y))
      caption = box.padded(mark.stampRim * scale)
      // Keep the close button off the last letter even on a tiny stamp.
      let gap = max(mark.stampRim * scale + 1, closeHitRadius - mark.captionPadding * scale)
      captionButton = center + CGPoint(x: side * (box.width + gap), y: 0)
    }
  }

  // The inner edge follows the selection ring, including when the tab is
  // on the left. The letter itself always faces the reader.
  private var tab: NSBezierPath {
    let path = NSBezierPath()
    let cap = center + CGPoint(x: side * (radius + 13), y: 0)
    path.appendArc(withCenter: cap, radius: 15, startAngle: -90, endAngle: 90, clockwise: side < 0)
    let angle: CGFloat = side > 0 ? 0 : 180
    let inset = radius - 3
    let arc = asin(15 / inset) * 180 / .pi
    path.appendArc(
      withCenter: center, radius: inset, startAngle: angle + side * arc,
      endAngle: angle - side * arc, clockwise: side > 0)
    path.close()
    return path
  }

  func hit(at point: CGPoint) -> Handle? {
    if (point - pointer).length <= pointerHitRadius { return .pointer }
    if caption == nil { return tab.contains(point) ? .addCaption : nil }
    return (point - captionButton).length <= closeHitRadius ? .removeCaption : nil
  }

  func draw() {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let ring = NSBezierPath(ovalIn: CGRect(origin: center, size: .zero).padded(radius))
    NSGraphicsContext.saveGraphicsState()
    if let caption {
      // Leave air around both the caption and its close button. Short
      // captions that fit inside the ring need no interruption in the arc.
      let clip = NSBezierPath(rect: ring.bounds.padded(2))
      let close = CGRect(origin: captionButton, size: .zero).padded(closeHitRadius)
      clip.appendRect(caption.padded(2).union(close))
      clip.windingRule = .evenOdd
      clip.addClip()
    }
    blue.setStroke()
    ring.lineWidth = 2
    ring.stroke()
    NSGraphicsContext.restoreGraphicsState()
    drawButton(at: pointer, handle: .pointer)
    if caption != nil {
      drawButton(at: captionButton, handle: .removeCaption)
    } else {
      NSColor.black.withAlphaComponent(0.8).setFill()
      tab.fill()
      let letter: NSString = "a"
      let font = NSFont(name: "HelveticaNeue-Bold", size: 20) ?? .boldSystemFont(ofSize: 20)
      let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
      let size = letter.size(withAttributes: attrs)
      letter.draw(
        at: captionButton - CGPoint(x: size.width / 2 - 0.5, y: size.height / 2 + 3.5),
        withAttributes: attrs)
    }
  }

  private func drawButton(at point: CGPoint, handle: Handle) {
    let solid = handle == .pointer && hasPointer
    let origin = CGRect(origin: point, size: .zero)
    NSGraphicsContext.saveGraphicsState()
    if !solid {
      let shadow = NSShadow()
      shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
      shadow.shadowBlurRadius = 3
      shadow.shadowOffset = .zero
      shadow.set()
    }
    NSColor.white.setFill()
    NSBezierPath(ovalIn: origin.padded(8)).fill()
    NSGraphicsContext.restoreGraphicsState()
    blue.setFill()
    NSBezierPath(ovalIn: origin.padded(6)).fill()
    guard !solid else { return }

    // Both glyphs have their intersection exactly at the dot center.
    let cross = NSBezierPath()
    let arm = handle == .removeCaption ? CGPoint(x: 2.25, y: 2.25) : CGPoint(x: 3, y: 0)
    for delta in [arm, CGPoint(x: -arm.y, y: arm.x)] {
      cross.move(to: point - delta)
      cross.line(to: point + delta)
    }
    NSColor.white.setStroke()
    cross.lineWidth = 2
    cross.stroke()
  }
}
