import AppKit

// The five UI positions are shared. Their rendered dimensions depend on the tool
// and on source density, never on the current fit percentage or display.
enum AnnotationSize: Int, CaseIterable {
  case smallest = 1
  case small, medium, large, largest

  var label: String {
    ["Smallest", "Small", "Medium", "Large", "Largest"][rawValue - 1]
  }

  func width(for tool: Tool, pixelScale: CGFloat) -> CGFloat {
    let i = rawValue - 1
    let stroke: CGFloat = [1, 3, 7, 15, 31][i] * pixelScale
    switch tool {
    case .arrow:
      // The tapered arrow's head has a fixed ten-pixel baseline plus a
      // density-dependent contribution. Store one tenth of its full span.
      let step: CGFloat = [1, 2, 3, 4, 6.5][i]
      return 1 + 1.125 * step * pixelScale
    case .highlight:
      // Keep the same width units as existing editable highlighter strokes.
      return stroke * 2 / Mark.highlighterMultiplier
    case .text:
      // Text widths in the project format are a quarter of the font size.
      return [12, 18, 24, 36, 48][i] * pixelScale / 4
    case .stamp:
      // Medium badges have a 56-point diameter at native zoom.
      return [2, 4, 7, 10, 16][i] * pixelScale
    case .mosaic:
      return [2, 4, 6, 10, 16][i] * pixelScale
    default:
      return stroke
    }
  }

  func apply(to mark: inout Mark, pixelScale: CGFloat) {
    mark.width = width(for: mark.tool, pixelScale: pixelScale)
    if mark.tool == .arrow {
      let head = mark.width * 10
      mark.arrowTailRatio = max(1.5, (head - 10) / 17.5) / head
    }
  }

  static func nearest(to mark: Mark, pixelScale: CGFloat) -> Self {
    func distance(_ size: Self) -> CGFloat {
      abs(size.width(for: mark.tool, pixelScale: pixelScale) - mark.width)
    }
    return allCases.min { distance($0) < distance($1) } ?? .medium
  }
}

// Ink, shapes and arrows share a size. A larger stroke should never change
// the font used by a label typed at the tail of an arrow.
struct SizePreferences {
  let defaults: UserDefaults
  private func setting(_ tool: Tool) -> (key: String, initial: AnnotationSize) {
    switch tool {
    case .text: return ("textSize", .medium)
    case .stamp: return ("stampSize", .medium)
    case .mosaic: return ("pixelateSize", .medium)
    default: return ("strokeSize", .largest)
    }
  }
  subscript(_ tool: Tool) -> AnnotationSize {
    get {
      let (name, initial) = setting(tool)
      return AnnotationSize(rawValue: defaults.integer(forKey: name)) ?? initial
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: setting(tool).key) }
  }
}
