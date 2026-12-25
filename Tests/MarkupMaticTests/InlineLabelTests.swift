import AppKit
import XCTest

@testable import MarkupMatic

final class InlineLabelTests: XCTestCase {
  private var label: Mark {
    Mark(tool: .text, a: CGPoint(x: 40, y: 60), b: .zero, text: "Update this caption")
  }
  private let frame = CGRect(x: 0, y: 0, width: 1200, height: 800)

  @MainActor
  func testNewTextIsShadowedAndPlainIsPerLabel() throws {
    _ = NSApplication.shared
    let canvas = Canvas(frame: frame)
    canvas.load(Artwork(), dirty: false)
    let mark = canvas.newMark(.text, at: frame.center)
    XCTAssertTrue(mark.outlined)
    XCTAssertEqual(mark.font.fontName, "Helvetica-Bold")
    canvas.beginText(mark)
    let editing = try XCTUnwrap(canvas.editing)
    editing.field.string = "Check this"
    editing.position()
    XCTAssertEqual(editing.field.font, mark.font)
    XCTAssertTrue(editing.draft.outlined)
    canvas.toggleOutline()
    canvas.finishText()
    XCTAssertEqual(canvas.art.marks.first?.outlined, false)
    XCTAssertTrue(canvas.newMark(.text, at: .zero).outlined)
    XCTAssertFalse(canvas.newMark(.stamp, at: .zero).outlined)
    canvas.selected = [0]
    canvas.toggleOutline()
    XCTAssertEqual(canvas.art.marks.first?.outlined, true)
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks.first?.outlined, false)

    // The new face and the original font both survive a project round trip.
    var mixed = canvas.art
    mixed.marks.append(label)
    let reopened = try Artwork.openProject(mixed.project())
    XCTAssertEqual(reopened.marks, mixed.marks)
    XCTAssertEqual(reopened.marks[0].font, mark.font)
    XCTAssertEqual(reopened.marks[1].font, NSFont.systemFont(ofSize: 24, weight: .semibold))
  }

  func testFiveFontSizesAndCompactShadowBelowTheOutline() throws {
    for scale: CGFloat in [1, 2] {
      var art = Artwork(pixelScale: scale)
      art.size = CGSize(width: 90 * scale, height: 95 * scale)
      let origin = CGPoint(x: 18 * scale, y: 18 * scale)
      var mark = Mark(
        tool: .text, a: origin, b: origin, rgb: 0xff2600, text: "H",
        outlined: true, textFace: .helveticaBold)
      for (size, points) in zip(AnnotationSize.allCases, [12, 18, 24, 36, 48]) {
        size.apply(to: &mark, pixelScale: scale)
        XCTAssertEqual(mark.font.pointSize, CGFloat(points) * scale)
      }
      art.marks = [mark]
      let pixels = NSBitmapImageRep(cgImage: try art.rendered())
      var red = [Int]()
      var shadow = [Int]()
      // Sample through the left stem of a large H on a white background.
      var channels = [Int](repeating: 0, count: pixels.samplesPerPixel)
      for y in 0..<pixels.pixelsHigh {
        pixels.getPixel(&channels, atX: Int(25 * scale), y: y)
        if channels[0] - channels[2] > 125 { red.append(y) }
        if channels[0] < 239 && abs(channels[0] - channels[2]) < 4 { shadow.append(y) }
      }
      let baseline = try XCTUnwrap(red.last)
      let first = try XCTUnwrap(shadow.first)
      let last = try XCTUnwrap(shadow.last)
      XCTAssertEqual(CGFloat(red.count) / scale, 36, accuracy: 1.5)
      XCTAssertEqual(CGFloat(first - baseline) / scale, 5, accuracy: 1.5)
      XCTAssertLessThanOrEqual(CGFloat(last - first) / scale, 5)
    }
  }

  func testWrappingFromEitherSideAndScaling() {
    let old = label
    let box = old.textBounds
    let left = old.adjustingText(.left, by: CGPoint(x: 80, y: 100))
    XCTAssertEqual(left.textBounds.maxX, box.maxX)
    XCTAssertEqual(left.a.x, box.minX + 80)
    XCTAssertGreaterThan(left.textBounds.height, box.height)
    let right = old.adjustingText(.right, by: CGPoint(x: -80, y: 0))
    XCTAssertEqual(right.a, old.a)
    XCTAssertEqual(right.wrap, left.wrap)
    let scaled = right.adjustingText(
      .scale, by: CGPoint(x: right.textBounds.width, y: right.textBounds.height))
    XCTAssertEqual(scaled.width, right.width * 2)
    XCTAssertEqual(scaled.textBounds.width, right.textBounds.width * 2)
    XCTAssertEqual(scaled.text, right.text)
  }

  func testHandleHitTargetsAreIndependentOfZoom() {
    for zoom: CGFloat in [0.25, 1, 3] {
      let r = label.textBounds.applying(CGAffineTransform(scaleX: zoom, y: zoom))
      for editing in [true, false] {
        let controls = LabelControls(content: r, visible: frame, editing: editing)
        for handle in LabelControls.Handle.allCases {
          let visible = !editing || handle == .left || handle == .right
          XCTAssertEqual(controls.hit(at: controls.point(handle)), visible ? handle : nil)
        }
        XCTAssertNil(controls.hit(at: r.center))
      }
    }
  }

  @MainActor
  func testTypingGrowsAnInlineViewAndCommitsOneChange() throws {
    _ = NSApplication.shared
    let canvas = Canvas(frame: frame)
    canvas.load(Artwork(), dirty: false)
    canvas.choose(.text)
    var newLabel = label
    newLabel.text = ""
    canvas.beginText(newLabel)
    let edit = try XCTUnwrap(canvas.editing)
    XCTAssertTrue(edit.superview === canvas)
    XCTAssertFalse(edit.field.drawsBackground)
    XCTAssertLessThan(edit.frame.width, 40)
    let firstHeight = edit.frame.height
    edit.field.string = "Fix"
    edit.position()
    XCTAssertGreaterThan(edit.frame.width, 20)
    XCTAssertLessThan(edit.frame.width, 80)
    edit.field.string = "Fix this\nsecond line"
    edit.position()
    XCTAssertGreaterThan(edit.frame.height, firstHeight)
    canvas.restyleLabel(color: 0x1684ff, size: 10)
    canvas.toggleOutline()
    XCTAssertFalse(canvas.dirty)
    XCTAssertTrue(canvas.art.marks.isEmpty)
    canvas.finishText()
    XCTAssertNil(canvas.editing)
    XCTAssertNil(edit.superview)
    let result = try XCTUnwrap(canvas.art.marks.first)
    XCTAssertEqual(result.text, "Fix this\nsecond line")
    XCTAssertNil(result.wrap)
    XCTAssertEqual(result.rgb, 0x1684ff)
    XCTAssertEqual(result.width, 10)
    XCTAssertTrue(result.outlined)
    canvas.edits.undo()
    XCTAssertTrue(canvas.art.marks.isEmpty)
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testNothingTypedOrChangedHasNoEffect() {
    _ = NSApplication.shared
    let canvas = Canvas(frame: frame)
    var art = Artwork()
    var cropped = label
    cropped.a.x = -12
    art.marks = [cropped]
    canvas.load(art, dirty: false)
    canvas.beginText(Mark(tool: .text, a: .zero, b: .zero))
    canvas.finishText()
    canvas.beginText(cropped, index: 0)
    canvas.finishText()
    XCTAssertEqual(canvas.art.marks, [cropped])
    XCTAssertEqual(canvas.art.size, art.size)
    XCTAssertFalse(canvas.dirty)
    XCTAssertFalse(canvas.edits.canUndo)
  }

  @MainActor
  func testTextWrapAndPositionAtFractionalZoom() throws {
    _ = NSApplication.shared
    let canvas = Canvas(frame: frame)
    canvas.load(Artwork(), dirty: false)
    canvas.zoom(0.65)
    var mark = label
    mark.a.x = 1100
    canvas.beginText(mark)
    let edit = try XCTUnwrap(canvas.editing)
    XCTAssertEqual(edit.frame.origin, canvas.offset + mark.a * canvas.scale)
    XCTAssertEqual(edit.frame.width, 100 * canvas.scale, accuracy: 0.001)
    XCTAssertEqual(edit.draft.wrap, 100)
    canvas.finishText()
    let finished = try XCTUnwrap(canvas.art.marks.first)
    XCTAssertEqual(finished.textBounds.width, 100)
    XCTAssertEqual(finished.text, mark.text)
  }

  @MainActor
  func testCopyImageCommitsInlineTextAndExcludesEditingControls() throws {
    _ = NSApplication.shared
    let canvas = Canvas(frame: frame)
    canvas.load(Artwork(), dirty: false)
    canvas.beginText(label)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(canvas.copyMarks(true, to: board))
    XCTAssertNil(canvas.editing)
    XCTAssertNil(board.data(forType: Clipboard.objects))
    guard case .image(let image) = try Clipboard.read(board) else { return XCTFail() }
    var expected = Artwork()
    expected.marks = [label]
    XCTAssertEqual(try Format.png.encode(XCTUnwrap(image.base)), try expected.export(.png))
  }

  func testTypingAfterAnArrowKeepsTheLabelBeyondItsTail() {
    for direction in [
      CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 0, y: 1),
    ] {
      let anchor = LabelAnchor(point: frame.center, direction: direction)
      for width: CGFloat in [4, 6, 10, 16] {
        var mark = label
        mark.width = width
        let placed = anchor.placed(mark, in: frame.size)
        XCTAssertFalse(placed.textBounds.contains(frame.center))
        XCTAssertTrue(frame.contains(placed.textBounds))
        XCTAssertFalse(placed.textBounds.contains(frame.center + direction * 50))
        XCTAssertEqual(placed.text, mark.text)
      }
    }
  }

  @MainActor
  func testEndingLabelAndTransformAreSeparateUndoSteps() throws {
    _ = NSApplication.shared
    let canvas = Canvas(frame: frame)
    canvas.load(Artwork(), dirty: false)
    canvas.beginText(label)
    canvas.finishText()
    canvas.replace(try canvas.art.resized(width: "600"), "Resize")
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.size, frame.size)
    XCTAssertEqual(canvas.art.marks, [label])
    canvas.edits.undo()
    XCTAssertTrue(canvas.art.marks.isEmpty)
    XCTAssertFalse(canvas.edits.canUndo)
    canvas.edits.redo()
    canvas.edits.redo()
    XCTAssertEqual(canvas.art.size, CGSize(width: 600, height: 400))
    XCTAssertEqual(canvas.art.marks.first?.text, label.text)
  }

  @MainActor
  func testExpandingAroundStampRetainsOffscreenMarks() {
    guard !UserDefaults.standard.bool(forKey: "fixedCanvas") else { return }
    var art = Artwork()
    let stamp = Mark(
      tool: .stamp, a: CGPoint(x: 1082, y: 100), b: .zero, width: 16, tail: CGPoint(x: 1, y: 0))
    XCTAssertGreaterThan(stamp.bounds.maxX, art.size.width)
    art.marks = [Mark(tool: .mosaic, a: CGPoint(x: -100, y: 20), b: CGPoint(x: -20, y: 60)), stamp]
    let canvas = Canvas(frame: frame)
    canvas.load(art, dirty: false)
    canvas.change("Nudge", expanding: IndexSet(integer: 1)) { $0.marks[1].a.x += 1 }
    XCTAssertEqual(canvas.art.marks.count, 2)
    XCTAssertTrue(canvas.art.rect.contains(canvas.art.marks[1].bounds))
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.size, art.size)
    XCTAssertEqual(canvas.art.marks, art.marks)
  }
}
