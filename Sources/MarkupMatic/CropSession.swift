import AppKit

// A preview lives in source pixels. Only Apply creates new image data or an undo entry.
struct CropSession {
  enum Mode: Int { case crop, resize }
  enum Dimension { case width, height }

  enum Grip: CaseIterable {
    case topLeft, topRight, bottomRight, bottomLeft, top, right, bottom, left

    var axes: (x: Int, y: Int) {
      switch self {
      case .topLeft: return (-1, -1)
      case .topRight: return (1, -1)
      case .bottomRight: return (1, 1)
      case .bottomLeft: return (-1, 1)
      case .top: return (0, -1)
      case .right: return (1, 0)
      case .bottom: return (0, 1)
      case .left: return (-1, 0)
      }
    }
    func center(in r: CGRect) -> CGPoint {
      CGPoint(x: r.midX + CGFloat(axes.x) * r.width / 2, y: r.midY + CGFloat(axes.y) * r.height / 2)
    }
  }

  enum Drag: Equatable {
    case adjust(Grip)
    case move, draw
  }

  let source: CGSize
  let mode: Mode
  private(set) var rect: CGRect
  private(set) var target: CGSize
  private(set) var factor: CGFloat = 1

  init(source: CGSize, mode: Mode = .crop) {
    self.source = source
    self.mode = mode
    self.rect = CGRect(origin: .zero, size: source)
    self.target = source
  }

  var dimensions: CGSize { mode == .crop ? rect.size : target }
  private var image: CGRect { CGRect(origin: .zero, size: source) }

  func drag(at p: CGPoint, tolerance: CGFloat, drawNew: Bool = false) -> Drag? {
    guard mode == .crop else { return nil }
    if !drawNew, rect.padded(tolerance).contains(p) {
      // Pick the closest handle first, even for crops smaller than the hit area.
      let nearest = Grip.allCases.min {
        ($0.center(in: rect) - p).length < ($1.center(in: rect) - p).length
      }!
      if (nearest.center(in: rect) - p).length <= tolerance { return .adjust(nearest) }
      let edge = tolerance / 2
      if abs(p.x - rect.minX) < edge { return .adjust(.left) }
      if abs(p.x - rect.maxX) < edge { return .adjust(.right) }
      if abs(p.y - rect.minY) < edge { return .adjust(.top) }
      if abs(p.y - rect.maxY) < edge { return .adjust(.bottom) }
      if rect != image && rect.contains(p) { return .move }
    }
    return image.contains(p) ? .draw : nil
  }

  // Always work from the mouse-down rectangle. This avoids drift after dragging past an edge.
  func dragging(_ drag: Drag, from start: CGPoint, to end: CGPoint, viewScale: CGFloat = 1) -> Self
  {
    var result = self
    let delta = end - start
    let dx = delta.x.rounded()
    let dy = delta.y.rounded()
    switch drag {
    case .move:
      result.rect.origin.x = max(0, min(source.width - rect.width, rect.minX + dx))
      result.rect.origin.y = max(0, min(source.height - rect.height, rect.minY + dy))
    case .draw:
      // Small pointer movements during a click must not replace an existing crop.
      guard min(abs(delta.x), abs(delta.y)) * viewScale >= 3 else { return self }
      let next = CGRect(from: start, to: end).integral.intersection(image)
      if !next.isEmpty { result.rect = next }
    case .adjust(let grip):
      var a = rect.origin
      var b = CGPoint(x: rect.maxX, y: rect.maxY)
      if grip.axes.x < 0 { a.x = min(b.x - 1, max(0, a.x + dx)) }
      if grip.axes.x > 0 { b.x = max(a.x + 1, min(source.width, b.x + dx)) }
      if grip.axes.y < 0 { a.y = min(b.y - 1, max(0, a.y + dy)) }
      if grip.axes.y > 0 { b.y = max(a.y + 1, min(source.height, b.y + dy)) }
      result.rect = CGRect(from: a, to: b)
    }
    return result
  }

  mutating func set(_ dimension: Dimension, to input: String) throws {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value.utf8.allSatisfy({ (48...57).contains($0) }), let n = Int(value), n > 0 else {
      throw ImageError.invalidWidth
    }
    let pixels = CGFloat(n)
    if mode == .resize {
      let ratio = pixels / (dimension == .width ? source.width : source.height)
      let next = CGSize(
        width: max(1, (source.width * ratio).rounded()),
        height: max(1, (source.height * ratio).rounded()))
      try Artwork.check(next)
      factor = ratio
      target = next
    } else {
      var next = rect
      if dimension == .width { next.size.width = pixels } else { next.size.height = pixels }
      guard next.width <= source.width, next.height <= source.height else {
        throw CropError.outOfBounds(source)
      }
      next.origin.x = min(next.minX, source.width - next.width)
      next.origin.y = min(next.minY, source.height - next.height)
      rect = next
    }
  }

  // A slider step represents an exact percentage. Round down to whole image pixels.
  mutating func setScale(_ scale: CGFloat) throws {
    guard scale > 0, scale.isFinite else { throw ImageError.invalidWidth }
    let next = CGSize(
      width: max(1, floor(source.width * scale + 1e-8)),
      height: max(1, floor(source.height * scale + 1e-8)))
    try Artwork.check(next)
    factor = scale
    target = next
  }

  func applied(to art: Artwork) throws -> Artwork {
    guard art.size == source else { throw ImageError.invalid }
    if dimensions == source { return art }
    if mode == .crop { return try art.framed(rect) }
    return try art.transformed(
      to: target,
      by: CGAffineTransform(
        scaleX: target.width / source.width, y: target.height / source.height))
  }

  enum CropError: LocalizedError {
    case outOfBounds(CGSize)

    var errorDescription: String? {
      switch self {
      case .outOfBounds(let size):
        return "The crop must fit inside \(Int(size.width)) × \(Int(size.height)) pixels."
      }
    }
  }
}
