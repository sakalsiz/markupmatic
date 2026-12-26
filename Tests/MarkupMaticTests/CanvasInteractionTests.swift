import AppKit
import XCTest

@testable import MarkupMatic

// Feed view coordinates through the same conversion as a real window event.
extension Canvas {
  func sendMouse(
    _ kind: NSEvent.EventType, at point: CGPoint, modifiers: NSEvent.ModifierFlags = []
  ) throws {
    let event = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: kind, location: convert(point, to: nil), modifierFlags: modifiers, timestamp: 0,
        windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    switch kind {
    case .leftMouseDown: mouseDown(with: event)
    case .leftMouseDragged: mouseDragged(with: event)
    case .leftMouseUp: mouseUp(with: event)
    default: XCTFail("Unexpected mouse event")
    }
  }

  func click(_ point: CGPoint, modifiers: NSEvent.ModifierFlags = []) throws {
    try sendMouse(.leftMouseDown, at: point, modifiers: modifiers)
    try sendMouse(.leftMouseUp, at: point, modifiers: modifiers)
  }
}

final class CanvasInteractionTests: XCTestCase {
  private let start = CGPoint(x: 160, y: 140)
  private let blank = CGPoint(x: 740, y: 320)

  @MainActor
  private func canvas(_ tool: Tool, marks: [Mark]) -> Canvas {
    _ = NSApplication.shared
    var art = Artwork()
    art.marks = marks
    let canvas = Canvas(frame: art.rect)
    canvas.load(art, dirty: false)
    canvas.choose(tool)
    return canvas
  }

  @MainActor
  func testClickAfterMovingStampJustDeselectsThenNextClickPlacesOne() throws {
    let stamp = Mark(tool: .stamp, a: start, b: start, text: "Fix", tail: .init(x: -1, y: 0))
    let canvas = canvas(.stamp, marks: [stamp])
    let end = start + CGPoint(x: 90, y: 70)
    try canvas.sendMouse(.leftMouseDown, at: start)
    try canvas.sendMouse(.leftMouseDragged, at: end)
    try canvas.sendMouse(.leftMouseUp, at: end)
    let moved = stamp.moved(end - start)
    XCTAssertEqual(canvas.art.marks, [moved])
    XCTAssertEqual(canvas.selected, [0])
    try canvas.click(blank)
    XCTAssertTrue(canvas.selected.isEmpty)
    XCTAssertEqual(canvas.art.marks, [moved])
    XCTAssertEqual(canvas.tool, .stamp)
    try canvas.click(blank)
    XCTAssertEqual(canvas.art.marks.map(\.a), [end, blank])
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [moved])
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [stamp])
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testEmptyPressClearsEveryKindOfSelectionWithoutStartingADrawing() throws {
    let annotations = Tool.allCases.filter { $0 != .crop }
    for tool in annotations {
      let mark = Mark(
        tool: tool, a: start, b: start + CGPoint(x: 140, y: 80),
        text: tool == .text ? "Caption" : "")
      let canvas = canvas(tool, marks: [mark])
      canvas.selected = [0]
      try canvas.sendMouse(.leftMouseDown, at: blank)
      XCTAssertTrue(canvas.selected.isEmpty, tool.rawValue)
      XCTAssertFalse(canvas.draggingMark, tool.rawValue)
      XCTAssertNil(canvas.editing, tool.rawValue)
      XCTAssertEqual(canvas.art.marks, [mark], tool.rawValue)
      let end = blank + CGPoint(x: 35, y: 32)
      try canvas.sendMouse(.leftMouseDragged, at: end)
      try canvas.sendMouse(.leftMouseUp, at: end)
      XCTAssertEqual(canvas.art.marks, [mark], tool.rawValue)
      XCTAssertFalse(canvas.dirty, tool.rawValue)
      XCTAssertFalse(canvas.edits.canUndo, tool.rawValue)
    }
  }

  @MainActor
  func testDirectSelectionAndMarqueeStillWorkWithStampToolActive() throws {
    let stamp = Mark(tool: .stamp, a: start, b: start)
    let label = Mark(tool: .text, a: .init(x: 420, y: 200), b: .zero, text: "Label")
    let canvas = canvas(.stamp, marks: [stamp, label])
    try canvas.click(start)
    try canvas.click(label.textBounds.center)
    XCTAssertEqual(canvas.selected, [1])
    try canvas.click(start, modifiers: .shift)
    XCTAssertEqual(canvas.selected, [0, 1])
    try canvas.click(blank)
    XCTAssertTrue(canvas.selected.isEmpty)
    try canvas.click(start)
    try canvas.sendMouse(.leftMouseDown, at: .zero, modifiers: .command)
    try canvas.sendMouse(.leftMouseDragged, at: blank, modifiers: .command)
    try canvas.sendMouse(.leftMouseUp, at: blank, modifiers: .command)
    XCTAssertEqual(canvas.selected, [0, 1])
    XCTAssertEqual(canvas.art.marks, [stamp, label])
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testTextToolRequiresAFreshClickToStartAnotherShadowedLabel() throws {
    let stamp = Mark(tool: .stamp, a: start, b: start)
    let canvas = canvas(.text, marks: [stamp])
    try canvas.click(start)
    try canvas.click(blank)
    XCTAssertNil(canvas.editing)
    XCTAssertTrue(canvas.selected.isEmpty)
    try canvas.click(blank)
    let label = try XCTUnwrap(canvas.editing)
    XCTAssertTrue(label.draft.outlined)
    label.field.string = "New"
    try canvas.click(start + CGPoint(x: 50, y: 130))
    XCTAssertNil(canvas.editing)
    XCTAssertEqual(canvas.art.marks.map(\.tool), [.stamp, .text])
    XCTAssertTrue(canvas.art.marks[1].outlined)
  }

  @MainActor
  func testOneClickArrowsPointAtTheClickInEveryQuadrantAndAtCenter() throws {
    let canvas = canvas(.arrow, marks: [])
    canvas.rgb = 0x1684ff
    for p in [
      CGPoint(x: 300, y: 200), CGPoint(x: 900, y: 600),
      CGPoint(x: 900, y: 200), CGPoint(x: 300, y: 600), canvas.art.rect.center,
    ] {
      try canvas.click(p)
      let mark = try XCTUnwrap(canvas.art.marks.first)
      XCTAssertEqual(mark.b, p)
      XCTAssertEqual((mark.a - p).length, 200, accuracy: 0.001)
      if p != canvas.art.rect.center {
        let expected = CGPoint(x: p.x < 600 ? 1 : -1, y: p.y < 400 ? 1 : -1).unit
        XCTAssertEqual((mark.a - p - expected * 200).length, 0, accuracy: 0.001)
      } else {
        XCTAssertEqual(mark.a, p - CGPoint(x: 200, y: 0))
      }
      XCTAssertEqual(mark.rgb, canvas.rgb)
      XCTAssertNotNil(mark.arrowTailRatio)
      XCTAssertTrue(mark.valid)
      XCTAssertTrue(canvas.selected.isEmpty)
      XCTAssertEqual(canvas.edits.undoActionName, "Arrow")
      canvas.edits.undo()
      XCTAssertTrue(canvas.art.marks.isEmpty)
      XCTAssertFalse(canvas.dirty)
      canvas.edits.redo()
      XCTAssertEqual(canvas.art.marks, [mark])
      canvas.edits.undo()
    }
  }

  @MainActor
  func testClickAnchorsAndScreenSizeAtFractionalZoomAndRetinaDensity() throws {
    for density: CGFloat in [1, 2] {
      var art = Artwork(pixelScale: density)
      art.size = CGSize(width: 1600 * density, height: 1200 * density)
      let canvas = canvas(.rectangle, marks: [])
      canvas.load(art, dirty: false)
      for zoom: CGFloat in [0.7, 1, 2] {
        canvas.zoom(zoom)
        let origin = CGPoint(x: 640, y: 450) * density
        let click = canvas.offset + origin * canvas.scale
        for tool: Tool in [.arrow, .rectangle, .rounded, .ellipse, .line] {
          canvas.choose(tool)
          try canvas.click(click)
          let mark = try XCTUnwrap(canvas.art.marks.first)
          let a = (mark.a - origin) * canvas.scale
          let b = (mark.b - origin) * canvas.scale
          let expected = CGPoint(x: 200, y: tool == .line ? 0 : 200)
          if tool == .arrow {
            XCTAssertEqual(a.length, 200, accuracy: 0.001)
            XCTAssertEqual(b.length, 0, accuracy: 0.001)
          } else {
            XCTAssertEqual((b - a - expected).length, 0, accuracy: 0.001)
            XCTAssertEqual((tool == .ellipse ? a + b : a).length, 0, accuracy: 0.001)
          }
          XCTAssertEqual(mark.width, canvas.sizes[tool].width(for: tool, pixelScale: density))
          XCTAssertEqual(try Artwork.openProject(canvas.art.project()).marks, [mark])
          canvas.edits.undo()
        }
      }
    }
  }

  @MainActor
  func testJitterIsAClickButDraggingAndDraggingBackAreNot() throws {
    let canvas = canvas(.rectangle, marks: [])
    let jitter = start + CGPoint(x: 1, y: 1)
    try canvas.sendMouse(.leftMouseDown, at: start)
    try canvas.sendMouse(.leftMouseDragged, at: jitter)
    try canvas.sendMouse(.leftMouseUp, at: jitter)
    XCTAssertEqual(canvas.art.marks.first?.b, start + CGPoint(x: 200, y: 200))
    canvas.edits.undo()
    let end = start + CGPoint(x: 75, y: 15)
    try canvas.sendMouse(.leftMouseDown, at: start)
    try canvas.sendMouse(.leftMouseDragged, at: end)
    try canvas.sendMouse(.leftMouseUp, at: end)
    XCTAssertEqual(canvas.art.marks.first?.b, end)
    canvas.edits.undo()
    // Even if mouseDown is immediately followed by mouseUp, preserve a
    // deliberate drag and the Shift constraint instead of placing a default.
    try canvas.sendMouse(.leftMouseDown, at: start)
    try canvas.sendMouse(.leftMouseUp, at: end, modifiers: .shift)
    XCTAssertEqual(canvas.art.marks.first?.b, start + CGPoint(x: 75, y: 75))
    canvas.edits.undo()
    try canvas.sendMouse(.leftMouseDown, at: start)
    try canvas.sendMouse(.leftMouseDragged, at: end)
    try canvas.sendMouse(.leftMouseDragged, at: start)
    try canvas.sendMouse(.leftMouseUp, at: start)
    XCTAssertTrue(canvas.art.marks.isEmpty)
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testInkDabsAreVisibleAndMovable() throws {
    for tool: Tool in [.marker, .highlight] {
      let canvas = canvas(tool, marks: [])
      try canvas.click(start)
      let mark = try XCTUnwrap(canvas.art.marks.first)
      let bitmap = NSBitmapImageRep(cgImage: try canvas.art.rendered())
      let center = try XCTUnwrap(bitmap.colorAt(x: Int(start.x), y: Int(start.y)))
      XCTAssertLessThan(center.greenComponent, 0.95)
      XCTAssertTrue(mark.hits(start, tolerance: 4))
      try canvas.click(start)
      XCTAssertEqual(canvas.selected, [0])
      XCTAssertEqual(canvas.art.marks.count, 1)
    }
  }

  @MainActor
  func testPixelateClickRequiresSourcePixelsAndClipsToImage() throws {
    let canvas = canvas(.mosaic, marks: [])
    try canvas.click(start)
    XCTAssertTrue(canvas.art.marks.isEmpty)
    let source = try Artwork.raster(.init(width: 240, height: 200)) { _ in }
    canvas.load(Artwork(image: source), dirty: false)
    try canvas.click(canvas.offset + start)
    let mark = try XCTUnwrap(canvas.art.marks.first)
    XCTAssertEqual(mark.tool, .mosaic)
    XCTAssertEqual(mark.a, start)
    XCTAssertEqual(mark.b, CGPoint(x: 240, y: 200))
    XCTAssertEqual(canvas.art.size, source.pixelSize)
    canvas.edits.undo()
    XCTAssertFalse(canvas.dirty)
  }
}
