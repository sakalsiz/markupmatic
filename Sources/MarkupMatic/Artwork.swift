import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageError: LocalizedError {
  case invalid, unsupported, tooLarge, render, invalidWidth
  var errorDescription: String? {
    switch self {
    case .invalidWidth: return "Enter a positive whole number of pixels without separators."
    case .invalid: return "This image or project could not be read."
    case .unsupported: return "Choose a supported still image or MarkupMatic project."
    case .tooLarge: return "Choose an image up to 64 megapixels and 16,384 pixels per side."
    case .render: return "The image could not be rendered in this format."
    }
  }
}

enum Format: String, CaseIterable {
  case png, jpg, heic, tiff, gif, bmp
  var type: UTType {
    switch self {
    case .png: return .png
    case .jpg: return .jpeg
    case .heic: return .heic
    case .tiff: return .tiff
    case .gif: return .gif
    case .bmp: return .bmp
    }
  }
  var lossy: Bool { self == .jpg || self == .heic }
  static var available: [Format] {
    let ids = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
    return allCases.filter { ids.contains($0.type.identifier) }
  }
  func encode(_ image: CGImage, quality: CGFloat = 0.85, pixelScale: CGFloat = 1) throws -> Data {
    let bytes = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil)
    else { throw ImageError.render }
    var options: [CFString: Any] =
      lossy ? [kCGImageDestinationLossyCompressionQuality: quality] : [:]
    if pixelScale == 2 {
      options[kCGImagePropertyDPIWidth] = 144
      options[kCGImagePropertyDPIHeight] = 144
    }
    CGImageDestinationAddImage(dest, image, options as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw ImageError.render }
    return bytes as Data
  }
}

extension CGImage {
  var pixelSize: CGSize { CGSize(width: width, height: height) }
  static func read(_ data: Data) throws -> CGImage {
    try decode(data).image
  }
  static func decode(_ data: Data) throws -> (image: CGImage, pixelScale: CGFloat) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let id = CGImageSourceGetType(source) as String?,
      Format.allCases.contains(where: { $0.type.identifier == id }) || id == "public.heif"
        || id == "org.webmproject.webp"
    else { throw ImageError.unsupported }
    guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let w = props[kCGImagePropertyPixelWidth] as? Int,
      let h = props[kCGImagePropertyPixelHeight] as? Int
    else { throw ImageError.invalid }
    try Artwork.check(CGSize(width: w, height: h))
    // The thumbnail API also rescales non-square DPI images. Decode full pixels
    // and apply only the orientation, keeping crop and annotation coordinates exact.
    guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
      throw ImageError.invalid
    }
    try Artwork.check(image.pixelSize)
    // PNG stores pixels per metre. Allow for rounding when identifying a 2x
    // screenshot, without treating arbitrary photo print resolutions as zoom.
    let retina = [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight].allSatisfy {
      guard let dpi = props[$0] as? Double else { return false }
      return abs(dpi - 144) < 0.5
    }
    let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
    return (try image.oriented(orientation), retina ? 2 : 1)
  }
  private func oriented(_ orientation: Int) throws -> CGImage {
    let image = self
    let width = CGFloat(image.width)
    let height = CGFloat(image.height)
    let transform: CGAffineTransform
    switch orientation {
    case 2: transform = .init(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0)
    case 3: transform = .init(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
    case 4: transform = .init(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
    case 5: transform = .init(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
    case 6: transform = .init(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
    case 7: transform = .init(a: 0, b: -1, c: -1, d: 0, tx: height, ty: width)
    case 8: transform = .init(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
    default: return image
    }
    let rect = CGRect(origin: .zero, size: image.pixelSize)
    return try Artwork.raster(rect.applying(transform).size) { context in
      context.concatenate(transform)
      Artwork.draw(image, in: rect, on: context)
    }
  }
}

struct Artwork {
  var base: CGImage?
  // Source pixels per point at 100%. Marks always store actual source pixels.
  let pixelScale: CGFloat
  var size: CGSize = CGSize(width: 1200, height: 800)
  var marks: [Mark] = []
  init(image: CGImage? = nil, pixelScale: CGFloat = 1) {
    base = image
    self.pixelScale = pixelScale == 2 ? 2 : 1
    if let image { size = image.pixelSize }
  }
  init(data: Data) throws {
    let decoded = try CGImage.decode(data)
    self.init(image: decoded.image, pixelScale: decoded.pixelScale)
  }
  var rect: CGRect { CGRect(origin: .zero, size: size) }
  var pointSize: CGSize { CGSize(width: size.width / pixelScale, height: size.height / pixelScale) }
  static func check(_ size: CGSize) throws {
    guard size.width >= 1, size.height >= 1, size.width <= 16384, size.height <= 16384,
      size.width * size.height <= 64_000_000
    else { throw ImageError.tooLarge }
  }

  // Use the same flipped, pixel-based drawing space for on-screen and offscreen rendering.
  static func raster(_ size: CGSize, _ paint: (CGContext) -> Void) throws -> CGImage {
    try check(size)
    guard
      let c = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw ImageError.render }
    c.translateBy(x: 0, y: size.height)
    c.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    paint(c)
    NSGraphicsContext.restoreGraphicsState()
    guard let result = c.makeImage() else { throw ImageError.render }
    return result
  }
  static func draw(_ image: CGImage, in r: CGRect, on c: CGContext) {
    c.saveGState()
    c.translateBy(x: r.minX, y: r.maxY)
    c.scaleBy(x: 1, y: -1)
    c.draw(image, in: CGRect(origin: .zero, size: r.size))
    c.restoreGState()
  }
  func background(_ c: CGContext) {
    if let base {
      Self.draw(base, in: rect, on: c)
    } else {
      NSColor.white.setFill()
      rect.fill()
    }
  }
  // Flattened images keep a two-pixel shadow at both source densities.
  // The canvas supplies its own zoom for the corresponding on-screen effect.
  func paint(_ c: CGContext, skipping: Int? = nil, shadowScale: CGFloat = 1) {
    background(c)
    for (index, mark) in marks.enumerated() where index != skipping {
      if mark.tool == .mosaic {
        mosaic(mark, on: c)
      } else {
        mark.paint(shadowScale: shadowScale)
      }
    }
  }
  private func mosaic(_ mark: Mark, on c: CGContext) {
    let r = CGRect(from: mark.a, to: mark.b).integral.intersection(rect)
    guard let base, !r.isEmpty, let piece = base.cropping(to: r) else { return }
    let block = max(8, mark.width * 2)
    let small = CGSize(
      width: max(1, floor(r.width / block)), height: max(1, floor(r.height / block)))
    guard
      let pixels = try? Self.raster(
        small,
        { ctx in
          ctx.interpolationQuality = .high
          Self.draw(piece, in: CGRect(origin: .zero, size: small), on: ctx)
        })
    else { return }
    c.saveGState()
    c.interpolationQuality = .none
    c.setBlendMode(.copy)
    Self.draw(pixels, in: r, on: c)
    c.restoreGState()
  }
  func rendered(opaque: Bool = false) throws -> CGImage {
    let img = try Self.raster(size) { paint($0) }
    if !opaque { return img }
    return try Self.raster(size) { c in
      NSColor.white.setFill()
      rect.fill()
      Self.draw(img, in: rect, on: c)
    }
  }
  func export(_ format: Format, quality: CGFloat = 0.85) throws -> Data {
    try format.encode(
      rendered(opaque: format.lossy || format == .bmp), quality: quality, pixelScale: pixelScale)
  }
  func transformed(to newSize: CGSize, by t: CGAffineTransform, discardOutside: Bool = false) throws
    -> Self
  {
    try Self.check(newSize)
    var copy = Artwork(pixelScale: pixelScale)
    copy.size = newSize
    if base != nil {
      copy.base = try Self.raster(newSize) { c in
        c.concatenate(t)
        background(c)
      }
    }
    copy.marks = marks.map { old in
      var m = old
      m.transform(t)
      // Captions remain upright across rotations and flips. Keep previously visible
      // labels legible while respecting any clipping the user already applied.
      if (t.a < 0 || t.b != 0) && (old.tool == .text || old.tool == .stamp) {
        let frame = CGRect(origin: .zero, size: newSize)
        let visible = rect.contains(old.bounds)
        if old.tool == .text {
          let center = old.textBounds.center.applying(t)
          if visible && m.bounds.width > frame.width {
            m.wrap = max(1, frame.width - max(4, m.thickness))
          }
          m.a = center - CGPoint(x: m.textBounds.width / 2, y: m.textBounds.height / 2)
        }
        if visible {
          let box = m.bounds
          let dx = max(-box.minX, min(0, frame.width - box.maxX))
          let dy = max(-box.minY, min(0, frame.height - box.maxY))
          m = m.moved(CGPoint(x: dx, y: dy))
        }
      }
      return m
    }
    if discardOutside {
      copy.marks.removeAll { !$0.bounds.intersects(CGRect(origin: .zero, size: newSize)) }
    }
    return copy
  }
  func resized(width input: String) throws -> Self {
    var preview = CropSession(source: size, mode: .resize)
    try preview.set(.width, to: input)
    return try preview.applied(to: self)
  }

  func framed(_ area: CGRect) throws -> Self {
    let r = area.integral
    return try transformed(
      to: r.size, by: CGAffineTransform(translationX: -r.minX, y: -r.minY),
      discardOutside: !r.contains(rect))
  }

  private struct Project: Codable {
    var version: Int
    var pixelScale: CGFloat?
    var png: Data?
    var size: CGSize
    var marks: [Mark]
  }
  func project() throws -> Data {
    // A successful Save must always yield a document the reader can reopen.
    try Self.check(size)
    guard marks.count <= 10_000, marks.allSatisfy(\.valid) else { throw ImageError.invalid }
    let data = try base.map { try Format.png.encode($0) }
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    return try encoder.encode(
      Project(
        version: 1, pixelScale: pixelScale == 1 ? nil : pixelScale, png: data, size: size,
        marks: marks))
  }
  static func openProject(_ data: Data) throws -> Self {
    let p = try PropertyListDecoder().decode(Project.self, from: data)
    try check(p.size)
    guard p.version == 1, [1, 2].contains(p.pixelScale ?? 1),
      p.size.width.rounded() == p.size.width,
      p.size.height.rounded() == p.size.height,
      p.marks.count <= 10_000, p.marks.allSatisfy(\.valid)
    else { throw ImageError.invalid }
    var result = Artwork(image: try p.png.map(CGImage.read), pixelScale: p.pixelScale ?? 1)
    if let base = result.base, base.pixelSize != p.size { throw ImageError.invalid }
    result.size = p.size
    result.marks = p.marks
    return result
  }
}

enum Clipboard {
  static let objects = NSPasteboard.PasteboardType("com.sakalsiz.markupmatic.annotations.v1")
  private static let sourceScale = NSPasteboard.PasteboardType(
    "com.sakalsiz.markupmatic.source-scale")
  enum Content {
    case annotations([Mark])
    case image(Artwork)
    case files([URL])
  }
  static func write(_ art: Artwork, selection: IndexSet, to board: NSPasteboard) throws {
    let item = NSPasteboardItem()
    if selection.isEmpty {
      let image = try art.rendered()
      guard item.setData(try Format.png.encode(image, pixelScale: art.pixelScale), forType: .png)
      else {
        throw ImageError.render
      }
      if let tif = try? Format.tiff.encode(image, pixelScale: art.pixelScale) {
        item.setData(tif, forType: .tiff)
      }
    } else {
      guard selection.count <= 10_000, selection.allSatisfy(art.marks.indices.contains)
      else { throw ImageError.invalid }
      let objectsToCopy = selection.map { art.marks[$0] }
      guard objectsToCopy.allSatisfy(\.valid) else { throw ImageError.invalid }
      guard item.setData(try JSONEncoder().encode(objectsToCopy), forType: objects) else {
        throw ImageError.render
      }
      // Leave the v1 annotation array readable by earlier releases.
      if art.pixelScale == 2 && !item.setString("2", forType: sourceScale) {
        throw ImageError.render
      }
    }
    board.clearContents()
    guard board.writeObjects([item]) else { throw ImageError.render }
  }
  static func read(_ board: NSPasteboard, targetScale: CGFloat? = nil) throws -> Content {
    if let bytes = board.data(forType: objects) {
      var marks = try JSONDecoder().decode([Mark].self, from: bytes)
      guard !marks.isEmpty, marks.count <= 10_000, marks.allSatisfy(\.valid) else {
        throw ImageError.invalid
      }
      let source: CGFloat = board.string(forType: sourceScale) == "2" ? 2 : 1
      if let targetScale, targetScale != source {
        let factor = targetScale / source
        let transform = CGAffineTransform(scaleX: factor, y: factor)
        for i in marks.indices { marks[i].transform(transform) }
        guard marks.allSatisfy(\.valid) else { throw ImageError.invalid }
      }
      return .annotations(marks)
    }
    if let files = board.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL]
    {
      let urls = files.compactMap(\.filePathURL).filter(\.isFileURL)
      if !urls.isEmpty { return .files(urls) }
    }
    for type in [
      NSPasteboard.PasteboardType.png, .tiff, .init("public.jpeg"), .init("public.heic"),
    ] {
      if let data = board.data(forType: type), let image = try? Artwork(data: data) {
        return .image(image)
      }
    }
    throw ImageError.unsupported
  }
}
