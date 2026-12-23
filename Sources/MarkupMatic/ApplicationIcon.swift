import AppKit

// The Dock icon and the smaller Finder variants use the same 1024-point drawing.
struct ApplicationIcon {
  private let context: CGContext
  private let scale: CGFloat

  static func image(in bundle: Bundle = .main) -> NSImage {
    // Read the icon file directly. The system may still have a previous build cached.
    if let filename = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
      let url = bundle.url(forResource: filename, withExtension: nil),
      let icon = NSImage(contentsOf: url), icon.isValid
    {
      return icon
    }
    // SwiftPM can launch the executable without a surrounding .app.
    let rep = bitmap(pixels: 1024)
    rep.size = NSSize(width: 512, height: 512)
    let icon = NSImage(size: rep.size)
    icon.addRepresentation(rep)
    return icon
  }

  static func bitmap(pixels: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)
    let drawing = ApplicationIcon(context: context, scale: scale)
    drawing.drawTile()
    drawing.drawScreenshot()
    drawing.drawArrow()
    return bitmap
  }

  private func color(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
    func channel(_ bit: Int) -> CGFloat { CGFloat((rgb >> bit) & 255) / 255 }
    return NSColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
  }

  private func gradient(_ path: NSBezierPath, _ colors: [Int], from start: CGPoint, to end: CGPoint)
  {
    let ramp = CGGradient(
      colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
      colors: colors.map { color($0).cgColor } as CFArray, locations: nil)!
    context.saveGState()
    path.addClip()
    context.drawLinearGradient(
      ramp, start: start, end: end,
      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
  }

  private func shadow(
    _ path: NSBezierPath, offset: CGFloat, blur: CGFloat, tint: Int, alpha: CGFloat
  ) {
    context.saveGState()
    context.setShadow(
      offset: CGSize(width: 0, height: -offset * scale), blur: blur * scale,
      color: color(tint, alpha: alpha).cgColor)
    color(tint).setFill()
    path.fill()
    context.restoreGState()
  }

  private func drawTile() {
    // Use the same continuous corner profile on the face and the fine bevel.
    func tile(inset: CGFloat) -> NSBezierPath {
      let min = 94 + inset
      let max = 1024 - min
      let shoulder: CGFloat = 330
      let control = min + (shoulder - min) * 0.35
      let p = NSBezierPath()
      p.move(to: CGPoint(x: shoulder, y: min))
      p.line(to: CGPoint(x: 1024 - shoulder, y: min))
      p.curve(
        to: CGPoint(x: max, y: shoulder), controlPoint1: CGPoint(x: 1024 - control, y: min),
        controlPoint2: CGPoint(x: max, y: control))
      p.line(to: CGPoint(x: max, y: 1024 - shoulder))
      p.curve(
        to: CGPoint(x: 1024 - shoulder, y: max), controlPoint1: CGPoint(x: max, y: 1024 - control),
        controlPoint2: CGPoint(x: 1024 - control, y: max))
      p.line(to: CGPoint(x: shoulder, y: max))
      p.curve(
        to: CGPoint(x: min, y: 1024 - shoulder), controlPoint1: CGPoint(x: control, y: max),
        controlPoint2: CGPoint(x: min, y: 1024 - control))
      p.line(to: CGPoint(x: min, y: shoulder))
      p.curve(
        to: CGPoint(x: shoulder, y: min), controlPoint1: CGPoint(x: min, y: control),
        controlPoint2: CGPoint(x: control, y: min))
      p.close()
      return p
    }
    let edge = tile(inset: 0)
    shadow(edge, offset: 14, blur: 26, tint: 0x150514, alpha: 0.31)
    gradient(
      edge, [0xffda85, 0xff9533, 0xdd2753, 0xa41148], from: CGPoint(x: 410, y: 94),
      to: CGPoint(x: 610, y: 930))
    gradient(
      tile(inset: 5), [0xffae2d, 0xff7620, 0xf9492d, 0xe91e4a, 0xca0e47],
      from: CGPoint(x: 325, y: 87), to: CGPoint(x: 735, y: 946))
  }

  private func drawScreenshot() {
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: 485, y: 516)
    context.rotate(by: -10 * .pi / 180)
    context.translateBy(x: -485, y: -516)
    let card = NSBezierPath(
      roundedRect: CGRect(x: 214, y: 245, width: 550, height: 540), xRadius: 80, yRadius: 80)
    shadow(card, offset: 26, blur: 46, tint: 0x77102e, alpha: 0.48)
    shadow(card, offset: 9, blur: 16, tint: 0x81162c, alpha: 0.33)
    gradient(
      card, [0xfff1e7, 0xdcbcc3, 0xe0c1c8], from: card.bounds.origin, to: CGPoint(x: 764, y: 785))
    let face = NSBezierPath(
      roundedRect: CGRect(x: 216, y: 246, width: 546, height: 526), xRadius: 80, yRadius: 80)
    gradient(
      face, [0xffffff, 0xfffefa, 0xf1eefb, 0xe1dff5], from: CGPoint(x: 380, y: 245),
      to: CGPoint(x: 550, y: 785))

    // At 16 pixels the title bar dots and short line would be subpixel noise.
    if scale * 1024 >= 32 {
      color(0xc5c6d6).setFill()
      for x: CGFloat in [266, 313, 360] {
        NSBezierPath(ovalIn: CGRect(x: x, y: 298, width: 32, height: 32)).fill()
      }
      color(0xa7acbf).setFill()
      NSBezierPath(
        roundedRect: CGRect(x: 537, y: 646, width: 142, height: 30), xRadius: 15, yRadius: 15
      ).fill()
    }
    color(0xa7acbf).setFill()
    NSBezierPath(
      roundedRect: CGRect(x: 315, y: 698, width: 364, height: max(30, 0.75 / scale)), xRadius: 15,
      yRadius: 15
    ).fill()
  }

  private func drawArrow() {
    let p = NSBezierPath()
    p.move(to: CGPoint(x: 339, y: 591))
    p.line(to: CGPoint(x: 397, y: 343))
    p.curve(
      to: CGPoint(x: 436, y: 344), controlPoint1: CGPoint(x: 404, y: 318),
      controlPoint2: CGPoint(x: 430, y: 317))
    p.line(to: CGPoint(x: 451, y: 417))
    p.curve(
      to: CGPoint(x: 740, y: 221), controlPoint1: CGPoint(x: 560, y: 332),
      controlPoint2: CGPoint(x: 679, y: 250))
    p.curve(
      to: CGPoint(x: 778, y: 262), controlPoint1: CGPoint(x: 780, y: 200),
      controlPoint2: CGPoint(x: 802, y: 224))
    p.curve(
      to: CGPoint(x: 552, y: 530), controlPoint1: CGPoint(x: 743, y: 320),
      controlPoint2: CGPoint(x: 648, y: 430))
    p.line(to: CGPoint(x: 623, y: 552))
    p.curve(
      to: CGPoint(x: 620, y: 591), controlPoint1: CGPoint(x: 649, y: 561),
      controlPoint2: CGPoint(x: 646, y: 587))
    p.line(to: CGPoint(x: 368, y: 623))
    p.curve(
      to: CGPoint(x: 339, y: 591), controlPoint1: CGPoint(x: 346, y: 626),
      controlPoint2: CGPoint(x: 334, y: 612))
    p.close()

    shadow(p, offset: 18, blur: 19, tint: 0x651333, alpha: 0.40)
    shadow(p, offset: 6, blur: 9, tint: 0x510327, alpha: 0.35)
    color(0xfff9f0).setStroke()
    p.lineJoinStyle = .round
    p.lineWidth = 34
    p.stroke()
    gradient(p, [0xb62318, 0xa00d48], from: CGPoint(x: 816, y: 190), to: CGPoint(x: 327, y: 658))
    p.transform(using: AffineTransform(translationByX: 0, byY: -12))
    gradient(
      p, [0xffaf1a, 0xff6a08, 0xf92428, 0xe61155], from: CGPoint(x: 609, y: 161),
      to: CGPoint(x: 440, y: 628))
  }
}
