import AppKit
import XCTest

@testable import MarkupMatic

final class CropSessionTests: XCTestCase {
  let source = CGSize(width: 512, height: 512)
  func testStartsAtFullImageAndSupportsAllEightGrips() {
    let state = CropSession(source: source)
    XCTAssertEqual(state.rect, CGRect(origin: .zero, size: source))
    XCTAssertEqual(CropSession.Grip.allCases.count, 8)
    for grip in CropSession.Grip.allCases {
      let start = grip.center(in: state.rect)
      XCTAssertEqual(state.drag(at: start, tolerance: 10), .adjust(grip))
      let (x, y) = grip.axes
      let end = start - CGPoint(x: x * 108, y: y * 94)
      let result = state.dragging(.adjust(grip), from: start, to: end)
      XCTAssertEqual(
        result.rect,
        CGRect(
          x: x < 0 ? 108 : 0, y: y < 0 ? 94 : 0,
          width: x == 0 ? 512 : 404, height: y == 0 ? 512 : 418))
    }
  }

  func testMoveRedrawAndClampWithoutDrift() {
    let state = CropSession(source: source)
    let a = CGPoint(x: 40, y: 60)
    let b = CGPoint(x: 240, y: 180)
    XCTAssertEqual(state.drag(at: a, tolerance: 10), .draw)
    let region = state.dragging(.draw, from: b, to: a)
    XCTAssertEqual(region.rect, CGRect(from: a, to: b))
    let p = region.rect.center
    XCTAssertEqual(region.drag(at: p, tolerance: 10), .move)
    XCTAssertEqual(region.drag(at: p, tolerance: 10, drawNew: true), .draw)
    let cross = CGPoint(x: 950, y: 900)
    let moved = region.dragging(.move, from: p, to: cross)
    XCTAssertEqual(moved.rect, CGRect(x: 312, y: 392, width: 200, height: 120))
    let shrunk = region.dragging(.adjust(.topLeft), from: a, to: cross)
    XCTAssertEqual(shrunk.rect, CGRect(x: 239, y: 179, width: 1, height: 1))
    let original = region.dragging(.adjust(.topLeft), from: a, to: a)
    XCTAssertEqual(original.rect, region.rect)
    XCTAssertNil(region.drag(at: CGPoint(x: -60, y: 20), tolerance: 10))
  }

  func testNumericCropValidationKeepsLastValidPreview() throws {
    var state = CropSession(source: source)
    try state.set(.width, to: "404")
    try state.set(.height, to: "418")
    state = state.dragging(.move, from: .zero, to: CGPoint(x: 100, y: 20))
    try state.set(.width, to: "450")
    XCTAssertEqual(state.rect, CGRect(x: 62, y: 20, width: 450, height: 418))
    for invalid in ["513", "-1", "0", "", "2.5", "1,000", "9px", "99999999999999999999"] {
      XCTAssertThrowsError(try state.set(.width, to: invalid))
      XCTAssertEqual(state.rect, CGRect(x: 62, y: 20, width: 450, height: 418))
    }
  }

  func testResizeSliderAndProportionalFields() throws {
    var resize = CropSession(source: source, mode: .resize)
    XCTAssertNil(resize.drag(at: .zero, tolerance: 10))
    try resize.setScale(0.9)
    XCTAssertEqual(resize.dimensions, CGSize(width: 460, height: 460))
    XCTAssertThrowsError(try resize.setScale(20))
    XCTAssertEqual(resize.factor, 0.9)
    var wide = CropSession(source: CGSize(width: 1200, height: 800), mode: .resize)
    try wide.set(.width, to: "600")
    XCTAssertEqual(wide.dimensions, CGSize(width: 600, height: 400))
    try wide.set(.height, to: "240")
    XCTAssertEqual(wide.dimensions, CGSize(width: 360, height: 240))
    XCTAssertThrowsError(try wide.set(.height, to: "16000"))
    XCTAssertEqual(wide.dimensions, CGSize(width: 360, height: 240))
  }

  @MainActor
  func testCancelRestoresZoomToolSelectionAndHistory() throws {
    var art = Artwork()
    art.marks = [Mark(tool: .line, a: CGPoint(x: 60, y: 60), b: CGPoint(x: 90, y: 90))]
    let canvas = Canvas(frame: .zero)
    canvas.load(art, dirty: false)
    canvas.choose(.ellipse)
    canvas.zoom(2)
    canvas.selectAll(nil)
    canvas.choose(.crop)
    var crop = try XCTUnwrap(canvas.cropSession)
    try crop.set(.width, to: "400")
    canvas.updateCrop(crop)
    XCTAssertEqual(canvas.art.size, art.size)
    XCTAssertEqual(canvas.art.marks, art.marks)
    XCTAssertFalse(canvas.dirty)
    canvas.beginCrop(.resize)
    XCTAssertEqual(canvas.cropSession?.dimensions, art.size)
    canvas.cancelCrop()
    XCTAssertEqual(canvas.tool, .ellipse)
    XCTAssertEqual(canvas.selected, IndexSet(integer: 0))
    XCTAssertFalse(canvas.fitting)
    XCTAssertEqual(canvas.scale, 2)
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testApplyAndUndoCropExactlyOnce() throws {
    var art = Artwork()
    art.marks = [Mark(tool: .arrow, a: CGPoint(x: 70, y: 80), b: CGPoint(x: 100, y: 100))]
    let canvas = Canvas(frame: .zero)
    canvas.load(art, dirty: false)
    canvas.beginCrop(.crop)
    canvas.applyCrop()
    XCTAssertFalse(canvas.edits.canUndo)
    canvas.beginCrop(.crop)
    let crop = try XCTUnwrap(canvas.cropSession)
    canvas.updateCrop(crop.dragging(.adjust(.topLeft), from: .zero, to: CGPoint(x: 40, y: 20)))
    canvas.applyCrop()
    XCTAssertNil(canvas.cropSession)
    XCTAssertEqual(canvas.art.size, CGSize(width: 1160, height: 780))
    XCTAssertEqual(canvas.art.marks.first?.a, CGPoint(x: 30, y: 60))
    XCTAssertTrue(canvas.dirty)
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.size, art.size)
    XCTAssertEqual(canvas.art.marks, art.marks)
    XCTAssertFalse(canvas.edits.canUndo)
    XCTAssertFalse(canvas.dirty)
    canvas.edits.redo()
    XCTAssertEqual(canvas.art.size.width, 1160)
  }

  func testPointerJitterNeverReplacesAnExistingCrop() throws {
    var state = CropSession(source: source)
    try state.set(.width, to: "200")
    for zoom: CGFloat in [0.2, 1, 4] {
      let a = CGPoint(x: 250, y: 60)
      let b = a + CGPoint(x: 2.5 / zoom, y: 2.5 / zoom)
      XCTAssertEqual(state.dragging(.draw, from: a, to: b, viewScale: zoom).rect, state.rect)
      let c = a + CGPoint(x: 6 / zoom, y: 5 / zoom)
      XCTAssertNotEqual(state.dragging(.draw, from: a, to: c, viewScale: zoom).rect, state.rect)
    }
  }

  @MainActor
  func testScaleLimitRestoresApplyForLastValidSize() throws {
    _ = NSApplication.shared
    let canvas = Canvas(frame: .zero)
    var large = Artwork()
    large.size = CGSize(width: 8000, height: 6000)
    canvas.load(large, dirty: false)
    canvas.beginCrop(.resize)
    let controls = CropControls(frame: .zero)
    controls.canvas = canvas
    controls.update(canvas.cropSession)
    let plus = try XCTUnwrap(
      controls.footer.subviews.compactMap { $0 as? ActionButton }.first { $0.title == "Scale up" })
    plus.run(plus)
    controls.update(canvas.cropSession)
    XCTAssertEqual(canvas.cropSession?.dimensions, CGSize(width: 8800, height: 6600))
    plus.run(plus)
    XCTAssertEqual(canvas.cropSession?.dimensions, CGSize(width: 8800, height: 6600))
    XCTAssertTrue(controls.canApply)
  }
}
