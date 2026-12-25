import AppKit
import XCTest

@testable import MarkupMatic

final class StampTests: XCTestCase {
  private let center = CGPoint(x: 160, y: 160)

  private func rendered(_ mark: Mark) throws -> NSBitmapImageRep {
    var art = Artwork()
    art.size = CGSize(width: 320, height: 320)
    art.marks = [mark]
    return NSBitmapImageRep(cgImage: try art.rendered())
  }

  @MainActor
  func testRejectedCrossIsCenteredInTheRenderedBadgeAtEverySize() throws {
    for size in AnnotationSize.allCases {
      let width = size.width(for: .stamp, pixelScale: 1)
      let mark = Mark(tool: .stamp, a: center, b: center, width: width)
      let pixels = try rendered(mark)
      // Measure the red ink inside the white disc, excluding the outer ring.
      let limit = Int(mark.radius * 0.60)
      var sum = CGPoint.zero
      var total: CGFloat = 0
      for y in -limit..<limit {
        for x in -limit..<limit {
          let delta = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
          guard delta.length < mark.radius * 0.60 else { continue }
          let c = try XCTUnwrap(pixels.colorAt(x: Int(center.x) + x, y: Int(center.y) + y))
          let ink = max(0, c.redComponent - c.greenComponent)
          sum = sum + delta * ink
          total += ink
        }
      }
      XCTAssertGreaterThan(total, 0)
      XCTAssertEqual(sum.x / total, 0, accuracy: 0.15, "width \(width)")
      XCTAssertEqual(sum.y / total, 0, accuracy: 0.15, "width \(width)")
    }
  }

  func testBroadPointerIsFilledAndSelectableInEveryDirection() throws {
    for step in 0..<8 {
      let angle = CGFloat(step) * .pi / 4
      let direction = CGPoint(x: cos(angle), y: sin(angle))
      let mark = Mark(tool: .stamp, a: center, b: center, width: 10, tail: direction)
      let pixels = try rendered(mark)
      let normal = CGPoint(x: -direction.y, y: direction.x)
      for side: CGFloat in [-0.43, 0.43] {
        let point = center + (direction * 1.18 + normal * side) * mark.radius
        XCTAssertTrue(mark.hits(point, tolerance: 0))
        let color = try XCTUnwrap(pixels.colorAt(x: Int(point.x), y: Int(point.y)))
        XCTAssertGreaterThan(color.redComponent - color.greenComponent, 0.4)
      }
      XCTAssertTrue(mark.hits(center + direction * (mark.radius * 0.7), tolerance: 0))
      XCTAssertFalse(mark.hits(center + direction * (mark.radius * 2), tolerance: 0))
    }
  }

  func testCaptionAndBadgeRemainSelectableWhenTheyOverlap() {
    for pointer: CGPoint? in [nil, .zero, CGPoint(x: 1, y: 0), CGPoint(x: -1, y: 0)] {
      var mark = Mark(tool: .stamp, a: center, b: center, width: 16, tail: pointer)
      let side: CGFloat = pointer?.x == 1 ? -1 : 1
      let controls = mark.handles(at: 0.5)
      XCTAssertGreaterThan((controls[0] - center).length, mark.radius)
      XCTAssertEqual(controls[1].x, center.x + side * mark.stampHandleRadius(at: 0.5))
      mark.text = "Fix"
      XCTAssertTrue(mark.hits(center, tolerance: 0))
      XCTAssertTrue(mark.hits(center + CGPoint(x: side * mark.radius * 0.5, y: 0), tolerance: 0))
      XCTAssertTrue(mark.hits(center + CGPoint(x: side * mark.radius * 1.5, y: 0), tolerance: 0))
    }
  }

  @MainActor
  func testRightwardPointerKeepsCaptionAndEditorOnLeft() throws {
    _ = NSApplication.shared
    let mark = Mark(tool: .stamp, a: center, b: center, text: "Fix", tail: CGPoint(x: 1, y: 0))
    let canvas = Canvas(frame: Artwork().rect)
    var art = Artwork()
    art.marks = [mark]
    canvas.load(art, dirty: false)
    canvas.beginText(mark, index: 0)
    let edit = try XCTUnwrap(canvas.editing)
    for text in ["Fix", "Check this"] {
      edit.field.string = text
      edit.position()
      XCTAssertLessThan(edit.frame.maxX, center.x - mark.radius)
      XCTAssertEqual(edit.frame.origin, edit.draft.captionOrigin)
    }
    canvas.finishText()
    let saved = try XCTUnwrap(canvas.art.marks.first)
    XCTAssertLessThanOrEqual(saved.caption.maxX, center.x)
    XCTAssertTrue(saved.hits(saved.caption.center, tolerance: 0))
    XCTAssertTrue(saved.hits(center + CGPoint(x: mark.radius * 1.5, y: 0), tolerance: 0))
  }

  @MainActor
  func testOutsideClickFinishesCaptionWithoutPlacingAnotherStamp() throws {
    _ = NSApplication.shared
    let stamp = Mark(tool: .stamp, a: center, b: center)
    var art = Artwork()
    art.marks = [stamp]
    let canvas = Canvas(frame: art.rect)
    canvas.load(art, dirty: false)
    canvas.choose(.stamp)
    canvas.beginText(stamp, index: 0)
    let edit = try XCTUnwrap(canvas.editing)
    edit.field.string = "Fix"
    edit.position()
    func click() throws {
      for kind: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
        let event = try XCTUnwrap(
          NSEvent.mouseEvent(
            with: kind, location: art.rect.center, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        if kind == .leftMouseDown {
          canvas.mouseDown(with: event)
        } else {
          canvas.mouseUp(with: event)
        }
      }
    }
    try click()
    XCTAssertNil(canvas.editing)
    XCTAssertEqual(canvas.art.marks.map(\.text), ["Fix"])
    XCTAssertEqual(canvas.tool, .stamp)
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [stamp])
    XCTAssertFalse(canvas.edits.canUndo)
    canvas.edits.redo()
    try click()
    XCTAssertEqual(canvas.art.marks.map(\.text), ["Fix", ""])
  }
}
