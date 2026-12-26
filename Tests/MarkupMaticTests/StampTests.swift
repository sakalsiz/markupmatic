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
  private func selectedStamp(_ mark: Mark) -> Canvas {
    _ = NSApplication.shared
    var art = Artwork(pixelScale: 2)
    art.marks = [mark]
    let canvas = Canvas(frame: CGRect(origin: .zero, size: art.pointSize))
    canvas.load(art, dirty: false)
    canvas.choose(.stamp)
    canvas.zoom(0.84)
    canvas.selected = [0]
    return canvas
  }

  @MainActor
  func testPointerAppearsOnPressWithoutDraggingAndCancelsOrUndoesAsOneEdit() throws {
    let stamp = Mark(tool: .stamp, a: center, b: center, width: 14)
    let canvas = selectedStamp(stamp)
    let controls = StampControls(mark: stamp, scale: canvas.scale, offset: canvas.offset)
    XCTAssertEqual(controls.radius, 63, accuracy: 0.1)
    XCTAssertEqual(controls.pointer.y, controls.center.y)
    XCTAssertEqual(controls.pointer.x, controls.center.x - controls.radius)

    try canvas.sendMouse(.leftMouseDown, at: controls.pointer)
    XCTAssertEqual(canvas.art.marks[0].tail, CGPoint(x: -1, y: 0))
    canvas.cancelGesture()
    XCTAssertEqual(canvas.art.marks, [stamp])
    XCTAssertFalse(canvas.edits.canUndo)

    canvas.selected = [0]
    try canvas.click(controls.pointer)
    let pointed = canvas.art.marks
    XCTAssertEqual(pointed.map(\.tail), [CGPoint(x: -1, y: 0)])
    XCTAssertEqual(canvas.selected, [0])
    try canvas.click(controls.pointer)
    XCTAssertEqual(canvas.art.marks, pointed)
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [stamp])
    XCTAssertFalse(canvas.edits.canUndo)
    canvas.edits.redo()
    XCTAssertEqual(canvas.art.marks, pointed)
  }

  @MainActor
  func testDraggingPlusAimsPointerAndDraggingIntoBadgeRemovesIt() throws {
    let stamp = Mark(tool: .stamp, a: center, b: center, width: 14)
    let canvas = selectedStamp(stamp)
    let controls = StampControls(mark: stamp, scale: canvas.scale, offset: canvas.offset)
    let right = controls.center + CGPoint(x: controls.radius, y: 0)
    try canvas.sendMouse(.leftMouseDown, at: controls.pointer)
    try canvas.sendMouse(.leftMouseDragged, at: right)
    try canvas.sendMouse(.leftMouseUp, at: right)
    let turned = canvas.art.marks[0]
    XCTAssertEqual(turned.tail?.x ?? 0, 1, accuracy: 0.001)
    let flipped = StampControls(mark: turned, scale: canvas.scale, offset: canvas.offset)
    XCTAssertEqual(flipped.hit(at: right), .pointer)
    XCTAssertEqual(flipped.hit(at: controls.pointer), .addCaption)
    let inside = controls.center + CGPoint(x: 5, y: -3)
    try canvas.sendMouse(.leftMouseDown, at: right)
    try canvas.sendMouse(.leftMouseDragged, at: inside)
    try canvas.sendMouse(.leftMouseUp, at: inside)
    XCTAssertEqual(canvas.art.marks, [stamp])
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [turned])
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [stamp])
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testCaptionTabAndCloseButtonOnBothSidesPreserveThePointer() throws {
    for direction: CGFloat in [-1, 1] {
      let stamp = Mark(
        tool: .stamp, a: CGPoint(x: 600, y: 400), b: .zero, width: 14,
        tail: CGPoint(x: direction, y: 0))
      let canvas = selectedStamp(stamp)
      let controls = StampControls(mark: stamp, scale: canvas.scale, offset: canvas.offset)
      let outerTab = controls.center - CGPoint(x: direction * (controls.radius + 23), y: 0)
      try canvas.click(outerTab)
      let field = try XCTUnwrap(canvas.editing?.field)
      XCTAssertEqual(field.string, "Rejected")
      XCTAssertEqual(field.selectedRange(), NSRange(location: 0, length: 8))
      try canvas.click(CGPoint(x: 45, y: 45))
      XCTAssertNil(canvas.editing)
      XCTAssertEqual(canvas.art.marks.map(\.text), ["Rejected"])
      let saved = canvas.art.marks[0]
      try canvas.click(controls.center)
      let current = StampControls(mark: saved, scale: canvas.scale, offset: canvas.offset)
      let tip = current.center - CGPoint(x: direction * saved.caption.width * canvas.scale, y: 0)
      XCTAssertEqual(current.captionButton.x, tip.x - direction * 3, accuracy: 0.5)
      XCTAssertEqual(current.captionButton.y, current.center.y)
      XCTAssertEqual(current.hit(at: current.captionButton), .removeCaption)
      XCTAssertNil(current.hit(at: current.center - CGPoint(x: 0, y: current.radius)))
      try canvas.click(current.captionButton)
      XCTAssertEqual(canvas.art.marks, [stamp])
      XCTAssertNil(canvas.editing)
      XCTAssertEqual(canvas.selected, [0])
      canvas.edits.undo()
      XCTAssertEqual(canvas.art.marks, [saved])
      canvas.edits.redo()
      XCTAssertEqual(canvas.art.marks, [stamp])
    }
  }

  @MainActor
  func testCaptionFirstKeepsPlusAvailableAndCloseTracksCustomTextAtDifferentZooms() throws {
    let stamp = Mark(tool: .stamp, a: CGPoint(x: 600, y: 400), b: .zero, width: 14)
    let canvas = selectedStamp(stamp)
    func controls() -> StampControls {
      StampControls(mark: canvas.art.marks[0], scale: canvas.scale, offset: canvas.offset)
    }
    try canvas.click(controls().captionButton)
    let field = try XCTUnwrap(canvas.editing?.field)
    field.string = "Check this line"
    canvas.finishText()
    try canvas.click(controls().center)
    let captionOnly = controls()
    XCTAssertFalse(captionOnly.hasPointer)
    XCTAssertEqual(captionOnly.hit(at: captionOnly.pointer), .pointer)
    XCTAssertEqual(captionOnly.hit(at: captionOnly.captionButton), .removeCaption)
    try canvas.click(captionOnly.pointer)
    XCTAssertEqual(canvas.art.marks[0].tail, CGPoint(x: -1, y: 0))
    XCTAssertEqual(canvas.art.marks[0].text, "Check this line")
    XCTAssertEqual(controls().captionButton, captionOnly.captionButton)
    canvas.zoom(1.25)
    let zoomed = controls()
    XCTAssertGreaterThan(zoomed.captionButton.x, captionOnly.captionButton.x)
    XCTAssertNil(zoomed.hit(at: captionOnly.captionButton))
    try canvas.click(zoomed.captionButton)
    XCTAssertEqual(canvas.art.marks.map(\.text), [""])
    XCTAssertTrue(controls().hasPointer)
  }

  @MainActor
  func testPlusInkIsCenteredAndBecomesASolidDotAtBothDisplayDensities() throws {
    var stamp = Mark(tool: .stamp, a: center, b: center)
    AnnotationSize.medium.apply(to: &stamp, pixelScale: 1)
    let controls = StampControls(mark: stamp, scale: 1, offset: .zero)
    XCTAssertEqual(controls.radius, 73)
    for density in [1, 2] {
      func pixels(_ mark: Mark) throws -> NSBitmapImageRep {
        let image = try Artwork.raster(CGSize(width: density * 20, height: density * 20)) { c in
          c.scaleBy(x: CGFloat(density), y: CGFloat(density))
          c.translateBy(x: 10 - controls.pointer.x, y: 10 - controls.pointer.y)
          StampControls(mark: mark, scale: 1, offset: .zero).draw()
        }
        return NSBitmapImageRep(cgImage: image)
      }
      let plus = try pixels(stamp)
      var pointed = stamp
      pointed.tail = CGPoint(x: -1, y: 0)
      let dot = try pixels(pointed)
      var sum = CGPoint.zero
      var ink: CGFloat = 0
      // Subtract the solid button to measure only the white cross.
      for y in 0..<plus.pixelsHigh {
        for x in 0..<plus.pixelsWide {
          let delta =
            CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
            - CGPoint(x: 10 * density, y: 10 * density)
          guard delta.length < 5 * CGFloat(density) else { continue }
          let white = try XCTUnwrap(plus.colorAt(x: x, y: y)).redComponent
          let blue = try XCTUnwrap(dot.colorAt(x: x, y: y)).redComponent
          XCTAssertLessThan(blue, 0.3)
          sum = sum + delta * (white - blue)
          ink += white - blue
        }
      }
      XCTAssertGreaterThan(ink, 12 * CGFloat(density * density))
      XCTAssertEqual(sum.x / ink, 0, accuracy: 0.1)
      XCTAssertEqual(sum.y / ink, 0, accuracy: 0.1)
    }
  }

  @MainActor
  func testRingLeavesCaptionClearOnBothSides() throws {
    for direction: CGFloat in [-1, 1] {
      let mark = Mark(
        tool: .stamp, a: center, b: center, width: 7, text: "Rejected",
        tail: CGPoint(x: direction, y: 0))
      let controls = StampControls(mark: mark, scale: 1, offset: .zero)
      let image = try Artwork.raster(CGSize(width: 320, height: 320)) { _ in controls.draw() }
      let pixels = NSBitmapImageRep(cgImage: image)
      let x = Int(center.x - direction * controls.radius)
      for y in Int(mark.caption.minY)...Int(mark.caption.maxY) {
        XCTAssertEqual(try XCTUnwrap(pixels.colorAt(x: x, y: y)).alphaComponent, 0)
      }
      XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 160, y: 87)).alphaComponent, 0.9)
    }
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
      let controls = StampControls(mark: mark, scale: 0.5, offset: .zero)
      XCTAssertGreaterThan((controls.pointer - controls.center).length, mark.radius * 0.5)
      let rim = controls.center + CGPoint(x: side * controls.radius, y: 0)
      XCTAssertEqual(controls.hit(at: rim), .addCaption)
      XCTAssertEqual(controls.hit(at: controls.captionButton), .addCaption)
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
    try canvas.click(art.rect.center)
    XCTAssertNil(canvas.editing)
    XCTAssertEqual(canvas.art.marks.map(\.text), ["Fix"])
    XCTAssertEqual(canvas.tool, .stamp)
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, [stamp])
    XCTAssertFalse(canvas.edits.canUndo)
    canvas.edits.redo()
    try canvas.click(art.rect.center)
    XCTAssertEqual(canvas.art.marks.map(\.text), ["Fix", ""])
  }
}
