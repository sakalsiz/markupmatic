import AppKit

enum Tool: String, CaseIterable, Codable {
  case arrow = "Arrow"
  case text = "Text"
  case rectangle = "Rectangle"
  case rounded = "Rounded Rectangle"
  case ellipse = "Ellipse"
  case line = "Line"
  case marker = "Marker"
  case highlight = "Highlighter"
  case stamp = "Stamp"
  case mosaic = "Pixelate"
  case crop = "Crop"
  var key: String {
    switch self {
    case .arrow: return "a"
    case .text: return "t"
    case .rectangle: return "r"
    case .rounded: return "u"
    case .ellipse: return "o"
    case .line: return "l"
    case .marker: return "m"
    case .highlight: return "i"
    case .stamp: return "p"
    case .mosaic: return "x"
    case .crop: return "k"
    }
  }
  var help: String { (self == .crop ? "Crop or Resize" : rawValue) + "  ⌥⌘" + key.uppercased() }
  var isInk: Bool { self == .marker || self == .highlight }
  var isBox: Bool { [.rectangle, .rounded, .ellipse, .mosaic, .crop].contains(self) }
}

enum Stamp: String, Codable, CaseIterable {
  case rejected = "Rejected"
  case attention = "Attention"
  case question = "Question"
  case approved = "Approved"
  case perfect = "Perfect"
  func drawSymbol(at center: CGPoint, radius: CGFloat, ink: NSColor) {
    let glyph: NSString
    switch self {
    case .rejected:
      // Both diagonals cross the exact center, independent of font metrics.
      let cross = NSBezierPath()
      for sign: CGFloat in [-1, 1] {
        let arm = CGPoint(x: 1, y: sign) * (radius * 0.25)
        cross.move(to: center - arm)
        cross.line(to: center + arm)
      }
      cross.lineWidth = radius * 0.18
      cross.lineCapStyle = .round
      ink.setStroke()
      cross.stroke()
      return
    case .attention: glyph = "!"
    case .question: glyph = "?"
    case .approved: glyph = "✓"
    case .perfect: glyph = "★"
    }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: radius * 1.15, weight: .heavy),
      .foregroundColor: ink,
    ]
    let size = glyph.size(withAttributes: attrs)
    glyph.draw(at: center - CGPoint(x: size.width / 2, y: size.height / 2), withAttributes: attrs)
  }
  var color: NSColor {
    switch self {
    case .rejected: return .systemRed
    case .attention: return .systemOrange
    case .question: return .systemBlue
    case .approved: return .systemGreen
    case .perfect: return .systemPurple
    }
  }
}

extension CGPoint {
  static func + (p: Self, q: Self) -> Self { .init(x: p.x + q.x, y: p.y + q.y) }
  static func - (p: Self, q: Self) -> Self { .init(x: p.x - q.x, y: p.y - q.y) }
  static func * (p: Self, f: CGFloat) -> Self { .init(x: p.x * f, y: p.y * f) }
  var length: CGFloat { hypot(x, y) }
  var unit: Self { self * (1 / max(0.001, length)) }
  var reasonable: Bool { abs(x) <= 100_000 && abs(y) <= 100_000 }
}

extension CGRect {
  init(from p: CGPoint, to q: CGPoint) {
    self.init(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
  }
  var center: CGPoint { CGPoint(x: midX, y: midY) }
  func padded(_ n: CGFloat) -> CGRect { insetBy(dx: -n, dy: -n) }
  var corners: [CGPoint] {
    [origin, CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
  }
}

extension NSColor {
  convenience init(rgb: Int) {
    func channel(_ n: Int) -> CGFloat { CGFloat((rgb >> n) & 255) / 255 }
    self.init(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
  }
  var rgb: Int {
    guard let c = usingColorSpace(.sRGB) else { return 0 }
    func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
  }
}

// All positions use source pixels, origin at the top left. Each gesture owns one value.
struct Mark: Codable, Equatable {
  var tool: Tool
  var a: CGPoint
  var b: CGPoint
  var rgb: Int = 0xff321e
  var width: CGFloat = 6
  var points: [CGPoint] = []
  var text = ""
  var stamp = Stamp.rejected
  var tail: CGPoint?
  var wrap: CGFloat?
  var outlined = false
  // Older projects omit this field. Preserve their original line breaks.
  enum TextFace: String, Codable { case helveticaBold }
  var textFace: TextFace?
  // Keep the taper proportional during resize. Earlier projects have no ratio
  // and keep their original straight-sided contour until explicitly restyled.
  var arrowTailRatio: CGFloat?

  var valid: Bool {
    tool != .crop && a.reasonable && b.reasonable && (tail?.reasonable ?? true)
      && (arrowTailRatio.map { tool == .arrow && (0.001...0.1).contains($0) } ?? true)
      && (0.1...512).contains(width) && (1...100_000).contains(wrap ?? 1)
      && text.utf8.count <= 65536 && points.count <= 200_000 && points.allSatisfy(\.reasonable)
  }
  var color: NSColor { NSColor(rgb: rgb) }
  var radius: CGFloat { width * 4 }
  var font: NSFont {
    let size = width * 4
    if textFace == .helveticaBold {
      return NSFont(name: "Helvetica-Bold", size: size) ?? .boldSystemFont(ofSize: size)
    }
    return .systemFont(ofSize: size, weight: .semibold)
  }
  var attributes: [NSAttributedString.Key: Any] {
    [.font: font, .foregroundColor: color]
  }
  var textStroke: CGFloat { outlined && textFace == .helveticaBold ? -2 : 0 }
  var textBounds: CGRect {
    let size = (text as NSString).boundingRect(
      with: CGSize(width: wrap ?? 100_000, height: 100_000),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes
    ).integral.size
    return CGRect(origin: a, size: CGSize(width: wrap ?? size.width + 2, height: size.height + 2))
  }
  var stampAxis: CGPoint? {
    guard let tail, tail.length >= 0.001 else { return nil }
    return tail.unit
  }
  var captionOnLeft: Bool { (stampAxis?.x ?? 0) > 0 }
  var captionFont: NSFont {
    let size = radius * 15 / 28
    return NSFont(name: "HelveticaNeue-Medium", size: size)
      ?? .systemFont(ofSize: size, weight: .medium)
  }
  private var captionInset: CGFloat { radius * 1.39 }
  var captionPadding: CGFloat { radius * 0.41 }
  var captionOrigin: CGPoint {
    let x = captionOnLeft ? caption.minX + captionPadding : a.x + captionInset
    return CGPoint(x: x, y: a.y - radius * 0.34)
  }
  var caption: CGRect {
    let w =
      (text as NSString).size(withAttributes: [.font: captionFont]).width
      + captionInset + captionPadding
    return CGRect(
      x: captionOnLeft ? a.x - w : a.x, y: a.y - radius * 0.54,
      width: w, height: radius * 1.08)
  }
  private var captionPath: NSBezierPath {
    let box = caption
    return NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2)
  }
  var stampRim: CGFloat { radius * 0.07 }
  private var stampBadge: NSBezierPath {
    let ring = radius - stampRim
    guard let axis = stampAxis else {
      return NSBezierPath(ovalIn: CGRect(origin: a, size: .zero).padded(ring))
    }
    // Replace a short arc of the ring with a flat-sided pointer. The resulting
    // contour gives the badge and pointer one continuous white border.
    let half = radius * 0.54
    let normal = CGPoint(x: -axis.y, y: axis.x) * half
    let shoulder = a + axis * (radius * 1.25)
    let angle = atan2(axis.y, axis.x) * 180 / .pi
    let gap = asin(half / ring) * 180 / .pi
    let p = NSBezierPath()
    p.appendArc(withCenter: a, radius: ring, startAngle: angle + gap, endAngle: angle + 360 - gap)
    p.line(to: shoulder - normal)
    p.line(to: a + axis * (radius * 1.68))
    p.line(to: shoulder + normal)
    p.close()
    return p
  }
  var path: NSBezierPath {
    let r = CGRect(from: a, to: b)
    let p = NSBezierPath()
    switch tool {
    case .arrow:
      if let arrowTailRatio { return taperedArrow(tailRatio: arrowTailRatio) }
      let axis = (b - a).unit
      let normal = CGPoint(x: -axis.y, y: axis.x)
      let length = (b - a).length
      let head = min(length * 0.68, width * 8.5)
      let neck = b - axis * (head * 0.77)
      let shoulder = b - axis * head
      let start = normal * min(width * 0.23, length * 0.04)
      let thick = normal * min(width * 1.6, head * 0.24)
      let wing = normal * (head * 0.47)
      p.move(to: a + start)
      for point in [neck + thick, shoulder + wing, b, shoulder - wing, neck - thick, a - start] {
        p.line(to: point)
      }
      p.curve(
        to: a + start, controlPoint1: a - start - axis * start.length,
        controlPoint2: a + start - axis * start.length)
      p.close()
    case .rectangle, .crop, .mosaic: return NSBezierPath(rect: r)
    case .rounded: return NSBezierPath(roundedRect: r, xRadius: width * 2, yRadius: width * 2)
    case .ellipse: return NSBezierPath(ovalIn: r)
    case .line:
      p.move(to: a)
      p.line(to: b)
    case .marker, .highlight:
      p.move(to: a)
      for point in points { p.line(to: point) }
      p.line(to: b)
    case .text: return NSBezierPath(rect: textBounds)
    case .stamp:
      p.append(stampBadge)
      if !text.isEmpty { p.append(captionPath) }
    }
    return p
  }
  private func taperedArrow(tailRatio: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    let length = (b - a).length
    guard length > 0 else { return p }
    let axis = (b - a).unit
    let normal = CGPoint(x: -axis.y, y: axis.x)
    // Short arrows reduce the entire head, leaving room for a visible shaft.
    let head = min(width * 10, length * 0.305)
    let shoulder = b - axis * head
    let neck = b - axis * (head * 1.1)
    let tail = head * tailRatio
    // A shorter shaft meets the arrowhead at a slightly narrower neck.
    let half = head * (0.255 - 0.105 * head / length)
    let span = neck - a
    let first = a + span * 0.56
    let second = a + span * 0.82
    let start = normal * tail
    let end = normal * half
    let c1 = normal * (tail + (half - tail) * 0.28)
    let c2 = normal * (tail + (half - tail) * 0.58)
    p.move(to: a + start)
    p.curve(to: neck + end, controlPoint1: first + c1, controlPoint2: second + c2)
    p.line(to: shoulder + normal * (head / 2))
    p.line(to: b)
    p.line(to: shoulder - normal * (head / 2))
    p.line(to: neck - end)
    p.curve(to: a - start, controlPoint1: second - c2, controlPoint2: first - c1)
    let cap = a - axis * (tail * 4 / 3)
    p.curve(to: a + start, controlPoint1: cap - start, controlPoint2: cap + start)
    p.close()
    return p
  }
  static let highlighterMultiplier: CGFloat = 3.5
  var thickness: CGFloat { tool == .highlight ? width * Self.highlighterMultiplier : width }
  var bounds: CGRect { path.bounds.padded(max(2, thickness / 2) + (tool == .stamp ? stampRim : 0)) }
  var handles: [CGPoint] {
    switch tool {
    case .arrow, .line: return [a, b]
    case .stamp, .text: return []  // Stamp and label controls are measured in view points.
    default: return tool.isBox ? CGRect(from: a, to: b).corners : []
    }
  }

  // A click creates an ordinary editable mark. Skitch's default spans 200
  // screen points at any zoom, with a different anchor for each kind of mark.
  mutating func placeClick(in image: CGRect, scale: CGFloat) {
    let side = 200 / scale
    let diagonal = CGPoint(x: side, y: side)
    switch tool {
    case .arrow:
      // Keep the tip on the click. Normalize each axis so a corner gives
      // a 45-degree arrow even on a wide screenshot.
      let delta = image.center - b
      let direction = CGPoint(x: delta.x / image.width, y: delta.y / image.height)
      // At the exact center there is no preferred direction. Point right.
      a = b + (direction == .zero ? CGPoint(x: -side, y: 0) : direction * (side / direction.length))
    case .line:
      b.x += side
    case .rectangle, .rounded:
      b = b + diagonal
    case .ellipse:
      a = a - diagonal * 0.5
      b = b + diagonal * 0.5
    case .mosaic:
      b = CGPoint(x: min(image.maxX, a.x + side), y: min(image.maxY, a.y + side))
    case .marker, .highlight, .stamp, .text, .crop:
      break
    }
  }

  func hits(_ point: CGPoint, tolerance: CGFloat) -> Bool {
    let shape = path.cgPath
    if [.arrow, .mosaic, .text, .stamp].contains(tool) && shape.contains(point) { return true }
    return shape.copy(
      strokingWithWidth: thickness + 2 * tolerance, lineCap: .round, lineJoin: .round, miterLimit: 2
    ).contains(point)
  }
  mutating func transform(_ t: CGAffineTransform) {
    a = a.applying(t)
    b = b.applying(t)
    points = points.map { $0.applying(t) }
    if let tail { self.tail = (tail.applying(t) - CGPoint.zero.applying(t)).unit }
    let scale = hypot(t.a, t.b)
    width = max(0.1, min(width * scale, 512))
    if let wrap { self.wrap = max(1, wrap * scale) }
  }
  func adjustingText(_ handle: LabelControls.Handle, by delta: CGPoint) -> Self {
    var result = self
    let box = textBounds
    let minimum = max(4, font.pointSize * 1.2)
    switch handle {
    case .left:
      let w = min(100_000, max(minimum, box.width - delta.x))
      result.wrap = w
      result.a.x = box.maxX - w
    case .right:
      result.wrap = min(100_000, max(minimum, box.width + delta.x))
    case .scale:
      let factor =
        1 + (delta.x * box.width + delta.y * box.height)
        / max(1, box.width * box.width + box.height * box.height)
      result.width = min(512, max(1, width * factor))
      if let wrap { result.wrap = min(100_000, max(1, wrap * result.width / width)) }
    case .outline: result.outlined.toggle()
    }
    return result
  }
  func moved(_ delta: CGPoint) -> Self {
    var result = self
    result.transform(CGAffineTransform(translationX: delta.x, y: delta.y))
    return result
  }

  // Core Graphics measures shadows in base coordinates. Keep the same short
  // downward cast at every tool size and account for zoom separately.
  private func setAnnotationShadow(scale: CGFloat) {
    NSGraphicsContext.current?.cgContext.setShadow(
      offset: CGSize(width: 0, height: -2 * scale), blur: 2 * scale,
      color: NSColor.black.withAlphaComponent(0.34).cgColor)
  }

  func paintText(scale: CGFloat, outlineOnly: Bool = false) {
    let box = textBounds
    let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.setLineJoin(.round)
    context.setMiterLimit(1)
    if outlined {
      let border: NSColor = rgb == 0xffffff ? .black : .white
      let halo: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: border, .strokeColor: border, .strokeWidth: -20,
      ]
      NSGraphicsContext.saveGraphicsState()
      setAnnotationShadow(scale: scale)
      // Composite the entire outline once, including adjoining glyphs.
      context.beginTransparencyLayer(
        in: box.padded(max(4, font.pointSize * 0.3)), auxiliaryInfo: nil)
      (text as NSString).draw(with: box, options: options, attributes: halo)
      context.endTransparencyLayer()
      NSGraphicsContext.restoreGraphicsState()
    }
    guard !outlineOnly else { return }
    var ink = attributes
    if textStroke != 0 {
      ink[.strokeWidth] = textStroke
      ink[.strokeColor] = color
    }
    (text as NSString).draw(with: box, options: options, attributes: ink)
  }

  func paint(shadowScale: CGFloat = 1, editingCaption: Bool = false) {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    color.set()
    switch tool {
    case .arrow:
      setAnnotationShadow(scale: shadowScale)
      path.fill()
    case .text: paintText(scale: shadowScale)
    case .stamp: paintStamp(editing: editingCaption, scale: shadowScale)
    case .mosaic, .crop: break
    default:
      let p = path
      p.lineWidth = thickness
      p.lineJoinStyle = .round
      p.lineCapStyle = .round
      if tool == .highlight { color.withAlphaComponent(0.36).setStroke() }
      p.stroke()
    }
  }

  private func paintStamp(editing: Bool, scale: CGFloat) {
    func draw(_ shape: NSBezierPath, fill: NSColor) {
      NSGraphicsContext.saveGraphicsState()
      setAnnotationShadow(scale: scale)
      NSColor.white.setStroke()
      shape.lineWidth = 2 * stampRim
      shape.lineJoinStyle = .round
      shape.stroke()
      NSGraphicsContext.restoreGraphicsState()
      fill.setFill()
      shape.fill()
    }
    if editing || !text.isEmpty {
      draw(captionPath, fill: NSColor(rgb: 0x242424))
      if !editing {
        (text as NSString).draw(
          at: captionOrigin, withAttributes: [.font: captionFont, .foregroundColor: NSColor.white])
      }
    }
    // Back the center with white before drawing the ring. Its inner rim
    // casts the same shadow onto the face as the outer rim casts below it.
    let face = NSBezierPath(ovalIn: CGRect(origin: a, size: .zero).padded(radius * 0.68))
    NSColor.white.setFill()
    face.fill()
    let ring = stampBadge
    ring.append(face)
    ring.windingRule = .evenOdd
    draw(ring, fill: stamp.color)
    stamp.drawSymbol(at: a, radius: radius, ink: stamp.color)
  }
}
