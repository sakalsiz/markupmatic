import AppKit

/// Layout is in screen points, including the breathing room around the image.
enum EditorLayout {
  static let rail: CGFloat = 57
  static let bar: CGFloat = 46
  static let margins = CGSize(width: 81, height: 64)
  static let minimum = CGSize(width: 710, height: 520)

  static func contentSize(for image: CGSize) -> CGSize {
    CGSize(
      width: max(minimum.width, ceil(image.width) + rail + margins.width),
      height: max(minimum.height, ceil(image.height) + 2 * bar + margins.height))
  }

  static func fitScale(for image: CGSize, in canvas: CGSize) -> CGFloat {
    max(
      0,
      min(
        1, (canvas.width - margins.width) / image.width,
        (canvas.height - margins.height) / image.height))
  }

  // Prefer natural size. Oversized images scale uniformly, while the initial
  // blank can use the full width of a short display.
  static func frame(
    for image: CGSize, blank: Bool, centeredAt center: CGPoint,
    visibleFrame: CGRect, titleHeight: CGFloat
  ) -> CGRect {
    let inset = max(
      0,
      min(
        12, (visibleFrame.width - minimum.width) / 2,
        (visibleFrame.height - minimum.height - titleHeight) / 2))
    let area = visibleFrame.insetBy(dx: inset, dy: inset)
    let canvas = CGSize(width: area.width - rail, height: area.height - titleHeight - 2 * bar)
    let scale = blank ? 1 : fitScale(for: image, in: canvas)
    let content = contentSize(for: CGSize(width: image.width * scale, height: image.height * scale))
    let width = min(content.width, area.width)
    let height = min(content.height + titleHeight, area.height)
    return CGRect(
      x: max(area.minX, min((center.x - width / 2).rounded(), area.maxX - width)),
      y: max(area.minY, min((center.y - height / 2).rounded(), area.maxY - height)),
      width: width, height: height)
  }
}
