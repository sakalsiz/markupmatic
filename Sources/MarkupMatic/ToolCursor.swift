import AppKit

enum ToolCursor {
  // View points, independent of the document's zoom and source resolution.
  static let hotSpot = CGPoint(x: 8, y: 8)

  @MainActor
  static func make(_ tool: Tool, rgb: Int, stamp: Stamp) -> NSCursor {
    let icon: RailIcon = tool == .stamp ? .stamp(stamp, colored: false) : .tool(tool)
    let color = tool == .stamp ? stamp.color : NSColor(rgb: rgb)
    let image = NSImage(size: CGSize(width: 36, height: 26), flipped: true) { _ in
      let plus = NSBezierPath()
      plus.move(to: CGPoint(x: 2, y: hotSpot.y))
      plus.line(to: CGPoint(x: 14, y: hotSpot.y))
      plus.move(to: CGPoint(x: hotSpot.x, y: 2))
      plus.line(to: CGPoint(x: hotSpot.x, y: 14))
      plus.lineCapStyle = .square
      NSColor.white.setStroke()
      plus.lineWidth = 4
      plus.stroke()
      NSColor.black.setStroke()
      plus.lineWidth = 2
      plus.stroke()

      // Use the rail artwork with a thin contrasting edge on busy screenshots.
      let ink = color.usingColorSpace(.sRGB) ?? color
      let light = 0.299 * ink.redComponent + 0.587 * ink.greenComponent + 0.114 * ink.blueComponent
      let edge: NSColor = light > 0.65 ? .black : .white
      let box = CGRect(x: 0, y: 0, width: 24, height: 24)
      let transform = NSAffineTransform()
      transform.translateX(by: 17, yBy: 8)
      transform.scale(by: 2.0 / 3)
      transform.concat()
      for dx in -1...1 {
        for dy in -1...1 where dx != 0 || dy != 0 {
          icon.draw(in: box.offsetBy(dx: CGFloat(dx), dy: CGFloat(dy)), ink: edge)
        }
      }
      icon.draw(in: box, ink: ink)
      return true
    }
    return NSCursor(image: image, hotSpot: hotSpot)
  }
}

extension LabelControls.Handle {
  @MainActor var cursor: NSCursor {
    switch self {
    case .left, .right: return .resizeLeftRight
    case .scale: return CropSession.Grip.bottomRight.cursor
    case .outline: return .pointingHand
    }
  }
}

extension CropSession.Drag {
  @MainActor var cursor: NSCursor {
    switch self {
    case .adjust(let grip): return grip.cursor
    case .draw: return .crosshair
    case .move: return .openHand
    }
  }
}

extension Mark {
  @MainActor func handleCursor(_ index: Int, dragging: Bool) -> NSCursor {
    guard tool.isBox else { return dragging ? .closedHand : .openHand }
    let corners: [CropSession.Grip] = [.topLeft, .topRight, .bottomRight, .bottomLeft]
    return corners[index].cursor
  }
}
