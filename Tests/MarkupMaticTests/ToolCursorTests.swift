import AppKit
import XCTest

@testable import MarkupMatic

final class ToolCursorTests: XCTestCase {
  private let start = CGPoint(x: 210, y: 220)
  private let blank = CGPoint(x: 760, y: 560)

  @MainActor
  private func canvas(with marks: [Mark] = []) -> Canvas {
    _ = NSApplication.shared
    var art = Artwork()
    art.marks = marks
    let canvas = Canvas(frame: art.rect)
    canvas.load(art, dirty: false)
    canvas.choose(.text)
    return canvas
  }

  @MainActor
  func testMouseMovementSwitchesTheAppKitCursorWithoutAPress() throws {
    let mark = Mark(tool: .arrow, a: start, b: start + CGPoint(x: 220, y: 0))
    let c = canvas(with: [mark])
    let previous = NSCursor.current
    defer { previous.set() }
    func hover(_ p: CGPoint) throws {
      let event = try XCTUnwrap(
        NSEvent.mouseEvent(
          with: .mouseMoved, location: c.convert(p, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 0, pressure: 0))
      c.mouseMoved(with: event)
    }
    try hover(blank)
    let badge = NSCursor.current
    XCTAssertEqual(badge.hotSpot, ToolCursor.hotSpot)
    try hover((mark.a + mark.b) * 0.5)
    XCTAssertTrue(NSCursor.current === NSCursor.openHand)
    try hover(blank)
    XCTAssertTrue(NSCursor.current === badge)
    XCTAssertTrue(c.selected.isEmpty)
    XCTAssertFalse(c.dirty)
  }

  @MainActor
  func testTextToolHoverMatchesClickOnEveryMarkAtDifferentZooms() throws {
    for tool in Tool.allCases where tool != .crop {
      let mark = Mark(
        tool: tool, a: start, b: start + CGPoint(x: 120, y: 60),
        text: [.text, .stamp].contains(tool) ? "Test" : "")
      let canvas = canvas(with: [mark])
      for zoom: CGFloat in [0.5, 1, 2] {
        canvas.zoom(zoom)
        let p: CGPoint
        switch tool {
        case .text: p = mark.textBounds.center
        case .stamp: p = mark.captionOrigin
        case .rectangle, .rounded, .ellipse: p = CGPoint(x: start.x + 60, y: start.y)
        default: p = (mark.a + mark.b) * 0.5
        }
        let target = canvas.offset + p * canvas.scale
        let empty = canvas.offset + blank * canvas.scale
        let badge = canvas.cursor(at: empty)
        XCTAssertTrue(canvas.cursor(at: target) === NSCursor.openHand, tool.rawValue)
        XCTAssertTrue(canvas.cursor(at: target, modifiers: .control) === badge)
        try canvas.sendMouse(.leftMouseDown, at: target)
        XCTAssertTrue(canvas.cursor(at: target) === NSCursor.closedHand)
        try canvas.sendMouse(.leftMouseUp, at: target)
        XCTAssertEqual(canvas.selected, [0])
        XCTAssertTrue(canvas.cursor(at: empty) === NSCursor.arrow)
        try canvas.click(empty)
        XCTAssertTrue(canvas.cursor(at: empty) === badge)
        XCTAssertNil(canvas.editing)
        XCTAssertFalse(canvas.edits.canUndo)
      }
    }
  }

  @MainActor
  func testHollowShapesAndEmptySpaceInsideArrowBoundsAreDrawTargets() throws {
    for tool: Tool in [.rectangle, .rounded, .ellipse, .arrow] {
      let mark = Mark(tool: tool, a: start, b: start + CGPoint(x: 210, y: 150))
      let c = canvas(with: [mark])
      let hole = tool == .arrow ? start + CGPoint(x: 165, y: 20) : mark.bounds.center
      XCTAssertTrue(mark.bounds.contains(hole))
      XCTAssertTrue(c.cursor(at: hole) === c.cursor(at: blank))
      try c.click(hole)
      XCTAssertNotNil(c.editing)
      XCTAssertTrue(c.selected.isEmpty)
      c.finishText()
      XCTAssertEqual(c.art.marks, [mark])
    }
  }

  @MainActor
  func testMoveHoverTracksOverlappingMarksAndUndo() throws {
    let stamp = Mark(tool: .stamp, a: start, b: start)
    let line = Mark(tool: .line, a: start, b: start + CGPoint(x: 175, y: 0))
    let c = canvas(with: [stamp, line])
    let badge = c.cursor(at: blank)
    XCTAssertTrue(c.cursor(at: start) === NSCursor.openHand)
    try c.sendMouse(.leftMouseDown, at: start)
    XCTAssertEqual(c.selected, [1])
    try c.sendMouse(.leftMouseDragged, at: blank)
    try c.sendMouse(.leftMouseUp, at: blank)
    XCTAssertTrue(c.cursor(at: blank) === NSCursor.openHand)
    XCTAssertTrue(c.cursor(at: start) === NSCursor.openHand)
    c.edits.undo()
    XCTAssertTrue(c.cursor(at: blank) === badge)
    XCTAssertTrue(c.cursor(at: start) === NSCursor.openHand)
    c.selectAll(nil)
    c.deleteSelection()
    XCTAssertTrue(c.cursor(at: start) === badge)
  }

  @MainActor
  func testStampControlsInlineCaretMarqueeAndCropTakePrecedence() throws {
    let mark = Mark(tool: .stamp, a: start, b: start)
    let c = canvas(with: [mark])
    let controls = StampControls(mark: mark, scale: c.scale, offset: c.offset)
    XCTAssertTrue(c.cursor(at: blank, modifiers: .command) === NSCursor.crosshair)
    try c.click(start)
    XCTAssertTrue(c.cursor(at: controls.pointer) === NSCursor.pointingHand)
    try c.click(controls.pointer)
    XCTAssertTrue(c.cursor(at: controls.pointer) === NSCursor.openHand)
    XCTAssertTrue(c.cursor(at: controls.captionButton) === NSCursor.pointingHand)
    try c.click(controls.captionButton)
    let editor = try XCTUnwrap(c.editing)
    XCTAssertTrue(c.cursor(at: editor.frame.center) === NSCursor.iBeam)
    XCTAssertTrue(c.cursor(at: blank) === NSCursor.arrow)
    try c.click(blank)
    c.beginCrop(.crop)
    XCTAssertTrue(c.cursor(at: start) === NSCursor.crosshair)
    let origin = c.offset + CGPoint(x: 50, y: 50) * c.scale
    try c.sendMouse(.leftMouseDown, at: origin)
    try c.sendMouse(.leftMouseDragged, at: blank)
    try c.sendMouse(.leftMouseUp, at: blank)
    XCTAssertTrue(c.cursor(at: start) === NSCursor.openHand)
    XCTAssertTrue(c.cursor(at: start, modifiers: .option) === NSCursor.crosshair)
    c.beginCrop(.resize)
    XCTAssertTrue(c.cursor(at: start) === NSCursor.arrow)
  }

  @MainActor
  func testTrackingSurvivesLayoutAndUsesLatestToolColorAndStamp() throws {
    let c = canvas()
    c.updateTrackingAreas()
    c.updateTrackingAreas()
    let areas = c.trackingAreas.filter { $0.owner === c }
    XCTAssertEqual(areas.count, 1)
    let area = try XCTUnwrap(areas.first)
    XCTAssertTrue(area.options.isSuperset(of: [.cursorUpdate, .mouseMoved, .inVisibleRect]))
    let red = c.cursor(at: blank)
    XCTAssertTrue(c.cursor(at: start) === red)
    c.rgb = 0x1684ff
    let blue = c.cursor(at: blank)
    XCTAssertFalse(red === blue)
    XCTAssertNotEqual(red.image.tiffRepresentation, blue.image.tiffRepresentation)
    for tool in Tool.allCases where tool != .crop && tool != .mosaic {
      c.choose(tool)
      let cursor = c.cursor(at: blank)
      XCTAssertEqual(cursor.hotSpot, ToolCursor.hotSpot)
      XCTAssertTrue(cursor === c.cursor(at: start))
      if tool == .stamp {
        c.stamp = .approved
        XCTAssertNotEqual(
          cursor.image.tiffRepresentation, c.cursor(at: blank).image.tiffRepresentation)
      }
    }
    XCTAssertTrue(c.cursor(at: CGPoint(x: -10, y: -10)) === NSCursor.arrow)
  }

  @MainActor
  func testCrosshairAndColoredToolBadgeAreDistinctAndLegibleAtBothDensities() throws {
    _ = NSApplication.shared
    for density: CGFloat in [1, 2] {
      var images = Set<Data>()
      for tool in Tool.allCases where tool != .crop {
        let cursor = ToolCursor.make(tool, rgb: 0x1684ff, stamp: .rejected)
        let image = cursor.image
        let bitmap = try Artwork.raster(
          CGSize(width: image.size.width * density, height: image.size.height * density)
        ) { context in
          context.scaleBy(x: density, y: density)
          image.draw(
            in: .init(origin: .zero, size: image.size), from: .zero, operation: .sourceOver,
            fraction: 1, respectFlipped: true, hints: nil)
        }
        XCTAssertTrue(try images.insert(Format.png.encode(bitmap)).inserted, tool.rawValue)
        let rep = NSBitmapImageRep(cgImage: bitmap)
        let p = cursor.hotSpot * density
        let center = try XCTUnwrap(rep.colorAt(x: Int(p.x), y: Int(p.y)))
        XCTAssertGreaterThan(center.alphaComponent, 0.95)
        XCTAssertLessThan(center.redComponent, 0.1)
        var colored = 0
        for y in 0..<bitmap.height {
          for x in Int(17 * density)..<bitmap.width {
            guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.7 else { continue }
            if tool == .stamp
              ? color.redComponent > color.blueComponent + 0.3
              : color.blueComponent > color.redComponent + 0.3
            {
              colored += 1
            }
          }
        }
        XCTAssertGreaterThan(colored, 8, tool.rawValue)
      }
    }
  }
}
