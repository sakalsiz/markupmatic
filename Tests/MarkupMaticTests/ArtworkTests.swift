import AppKit
import ImageIO
import XCTest

@testable import MarkupMatic

final class ArtworkTests: XCTestCase {
  let arrow = Mark(tool: .arrow, a: .init(x: 2, y: 2), b: .init(x: 40, y: 42), width: 3)
  func sample() throws -> Artwork {
    let base = try Artwork.raster(CGSize(width: 64, height: 48)) { ctx in
      ctx.setFillColor(NSColor.red.cgColor)
      ctx.fill(CGRect(x: 0, y: 0, width: 15, height: 10))
    }
    var art = Artwork(image: base)
    art.marks = [arrow]
    return art
  }
  func testOutlinedLabelHasNoMiterSpikes() throws {
    let position = CGPoint(x: 32, y: 40)
    let label = Mark(tool: .text, a: position, b: position, width: 16, text: "Meet", outlined: true)
    let image = try Artwork.raster(CGSize(width: 240, height: 160)) { _ in label.paint() }
    let pixels = NSBitmapImageRep(cgImage: image)
    // At 64 pt the 20% outline extends about 6 pixels. Ignore the soft shadow.
    var hasWhiteOutline = false
    var firstSolidRow = pixels.pixelsHigh
    for y in 0..<pixels.pixelsHigh {
      for x in 0..<pixels.pixelsWide {
        guard let color = pixels.colorAt(x: x, y: y), color.alphaComponent > 0.85 else { continue }
        firstSolidRow = min(y, firstSolidRow)
        if color.greenComponent > 0.9 && color.blueComponent > 0.9 { hasWhiteOutline = true }
      }
    }
    XCTAssertTrue(hasWhiteOutline)
    XCTAssertGreaterThanOrEqual(firstSolidRow, Int(position.y) - 6)
  }

  func testImageRoundTrip() throws {
    var art = try sample()
    art.marks = []
    let image = try CGImage.read(art.export(.png))
    XCTAssertEqual(image.pixelSize, art.size)
    let rep = NSBitmapImageRep(cgImage: image)
    XCTAssertEqual(rep.colorAt(x: 3, y: 3)?.alphaComponent, 1)
    XCTAssertEqual(rep.colorAt(x: 3, y: 42)?.alphaComponent, 0)
    XCTAssertEqual(try CGImage.read(art.export(.jpg)).pixelSize, art.size)
  }
  func testCopyFallbackAndSelection() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let art = try sample()
    try Clipboard.write(art, selection: IndexSet(integer: 0), to: board)
    guard case .annotations(let pasted) = try Clipboard.read(board) else { return XCTFail() }
    XCTAssertEqual(pasted, [arrow])
    try Clipboard.write(art, selection: [], to: board)
    XCTAssertNil(board.data(forType: Clipboard.objects))
    XCTAssertNotNil(board.data(forType: .png))
    XCTAssertNotNil(board.data(forType: .tiff))
    guard case .image(let image) = try Clipboard.read(board) else { return XCTFail() }
    XCTAssertEqual(image.size, art.size)
    let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(image.base))
    XCTAssertGreaterThan(rep.colorAt(x: 30, y: 31)?.alphaComponent ?? 0, 0.7)
  }
  func testProjectAndCrop() throws {
    let art = try sample()
    let decoded = try Artwork.openProject(art.project())
    XCTAssertEqual(decoded.marks, art.marks)
    let crop = try decoded.framed(CGRect(x: 1, y: 2, width: 30, height: 22))
    XCTAssertEqual(crop.marks[0].a, CGPoint(x: 1, y: 0))
    XCTAssertEqual(crop.size, CGSize(width: 30, height: 22))
    XCTAssertThrowsError(try Artwork.check(CGSize(width: 100000, height: 1)))
    XCTAssertThrowsError(try Artwork.openProject(Data()))
  }
  @MainActor
  func testEditablePasteBetweenCanvases() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let first = Canvas(frame: .zero)
    let second = Canvas(frame: .zero)
    first.load(try sample(), dirty: false)
    second.load(Artwork(), dirty: false)
    first.selectAll(nil)
    XCTAssertTrue(first.copyMarks(false, to: board))
    XCTAssertTrue(second.accept(board))
    XCTAssertEqual(second.art.marks.first?.tool, .arrow)
    XCTAssertEqual(second.selected, IndexSet(integer: 0))
    XCTAssertTrue(second.dirty)
    second.edits.undo()
    XCTAssertTrue(second.art.marks.isEmpty)
    XCTAssertFalse(second.dirty)
    second.edits.redo()
    XCTAssertEqual(second.art.marks.count, 1)
    XCTAssertTrue(first.copyMarks(true, to: board))
    XCTAssertNil(board.data(forType: Clipboard.objects))
    XCTAssertEqual(first.art.marks, [arrow])
  }

  func testMosaicAndTransparency() throws {
    var art = try sample()
    art.marks = [Mark(tool: .mosaic, a: .zero, b: CGPoint(x: 24, y: 24), width: 12)]
    let pixels = NSBitmapImageRep(cgImage: try art.rendered())
    let top = try XCTUnwrap(pixels.colorAt(x: 1, y: 1))
    let bottom = try XCTUnwrap(pixels.colorAt(x: 21, y: 21))
    XCTAssertEqual(top.alphaComponent, bottom.alphaComponent, accuracy: 0.01)
    XCTAssertEqual(pixels.colorAt(x: 44, y: 42)?.alphaComponent, 0)
    XCTAssertEqual(art.size, try CGImage.read(art.export(.png)).pixelSize)
  }

  func testProjectPreservesStampAndText() throws {
    var art = Artwork()
    var stamp = Mark(tool: .stamp, a: .init(x: 50, y: 30), b: .zero)
    stamp.tail = .init(x: -1, y: 0)
    stamp.text = "Fix"
    var label = Mark(tool: .text, a: .init(x: 98, y: 72), b: .zero)
    label.text = "A\nB"
    label.wrap = 180
    art.marks = [stamp, label]
    let copy = try Artwork.openProject(art.project())
    XCTAssertNil(copy.base)
    XCTAssertEqual(art.marks, copy.marks)
    XCTAssertEqual(art.size, copy.size)
  }

  func testInvalidSelectionLeavesClipboardIntact() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("Keep this", forType: .string)
    var art = try sample()
    XCTAssertThrowsError(try Clipboard.write(art, selection: IndexSet(integer: 1), to: board))
    art.marks[0].width = 0
    XCTAssertThrowsError(try Clipboard.write(art, selection: IndexSet(integer: 0), to: board))
    XCTAssertEqual(board.string(forType: .string), "Keep this")
    XCTAssertThrowsError(try art.project())
  }

  func testExternalClipboardImageAndLink() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let art = try sample()
    board.setData(try art.export(.png), forType: .png)
    guard case .image(let image) = try Clipboard.read(board) else { return XCTFail() }
    XCTAssertEqual(image.size, art.size)
    board.clearContents()
    board.setString("https://example.com/image.png", forType: .URL)
    XCTAssertThrowsError(try Clipboard.read(board))
  }

  func testRepeatedExpansionKeepsBlankWhite() throws {
    var art = Artwork()
    art.size = CGSize(width: 64, height: 48)
    art.marks = [arrow]
    let first = try art.framed(CGRect(x: -10, y: 0, width: 74, height: 48))
    let second = try first.framed(CGRect(x: 0, y: -10, width: 74, height: 58))
    XCTAssertNil(second.base)
    XCTAssertEqual(second.marks.first?.a, CGPoint(x: 12, y: 12))
    let rep = NSBitmapImageRep(cgImage: try second.rendered())
    XCTAssertEqual(rep.colorAt(x: 5, y: 2)?.alphaComponent, 1)
  }
  func testResizeUsesWholeOutput() throws {
    let art = try sample()
    let scaled = try art.resized(width: "17")
    XCTAssertEqual(scaled.size, CGSize(width: 17, height: 13))
    XCTAssertEqual(scaled.marks[0].b.y, 42 * 13.0 / 48.0, accuracy: 0.0001)
    XCTAssertThrowsError(try art.resized(width: "1,200"))
    XCTAssertThrowsError(try art.resized(width: "0"))
    XCTAssertThrowsError(try art.resized(width: "-1"))
  }
  @MainActor
  func testConsecutiveNudgesUndoTogether() throws {
    let c = Canvas(frame: .zero)
    c.load(try sample(), dirty: false)
    c.selectAll(nil)
    for _ in 0..<70 {
      c.change("Nudge") { $0.marks[0].a.x += 1 }
    }
    c.edits.undo()
    XCTAssertEqual(c.art.marks[0], arrow)
    XCTAssertFalse(c.dirty)
  }
  func testHitTesting() {
    XCTAssertTrue(arrow.hits(CGPoint(x: 20, y: 21), tolerance: 1))
    XCTAssertFalse(arrow.hits(CGPoint(x: 5, y: 38), tolerance: 1))
    let box = Mark(tool: .rectangle, a: .zero, b: .init(x: 100, y: 100))
    XCTAssertFalse(box.hits(.init(x: 50, y: 50), tolerance: 1))
  }

  func testFilePasteReturnsEveryLocalFileInOrder() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let urls = [URL(fileURLWithPath: "/tmp/first.png"), URL(fileURLWithPath: "/tmp/second.jpg")]
    XCTAssertTrue(board.writeObjects(urls as [NSURL]))
    guard case .files(let result) = try Clipboard.read(board) else { return XCTFail() }
    XCTAssertEqual(result, urls)
  }

  func testDifferentHorizontalAndVerticalDPIKeepsPixelDimensions() throws {
    let art = try sample()
    for orientation in 1...8 {
      let data = NSMutableData()
      let dest = try XCTUnwrap(
        CGImageDestinationCreateWithData(data, "public.tiff" as CFString, 1, nil))
      let metadata: [CFString: Any] = [
        kCGImagePropertyDPIWidth: 204, kCGImagePropertyDPIHeight: 98,
        kCGImagePropertyOrientation: orientation,
      ]
      CGImageDestinationAddImage(dest, try XCTUnwrap(art.base), metadata as CFDictionary)
      XCTAssertTrue(CGImageDestinationFinalize(dest))
      let decoded = try CGImage.read(data as Data)
      let expected =
        orientation <= 4 ? art.size : CGSize(width: art.size.height, height: art.size.width)
      XCTAssertEqual(decoded.pixelSize, expected)
      let pixels = NSBitmapImageRep(cgImage: decoded)
      let x = [2, 3, 6, 7].contains(orientation) ? decoded.width - 4 : 3
      let y = [3, 4, 7, 8].contains(orientation) ? decoded.height - 4 : 3
      XCTAssertEqual(pixels.colorAt(x: x, y: y)?.alphaComponent, 1, "orientation \(orientation)")
      XCTAssertEqual(
        pixels.colorAt(x: decoded.width - 1 - x, y: decoded.height - 1 - y)?.alphaComponent, 0)
    }
  }

  func testFlippedStampAndRotatedLabelStayInsideImage() throws {
    var art = Artwork()
    art.size = CGSize(width: 900, height: 320)
    let label = Mark(
      tool: .text, a: CGPoint(x: 40, y: 50), b: .zero,
      text: "Please check the very long caption at the top of this image")
    let stamp = Mark(tool: .stamp, a: CGPoint(x: 60, y: 180), b: .zero, text: "Approved")
    art.marks = [stamp, label]
    let mirrored = try art.transformed(
      to: art.size, by: .init(a: -1, b: 0, c: 0, d: 1, tx: art.size.width, ty: 0))
    XCTAssertTrue(mirrored.marks.allSatisfy { mirrored.rect.contains($0.bounds) })
    let rotated = try art.transformed(
      to: CGSize(width: 320, height: 900),
      by: .init(a: 0, b: 1, c: -1, d: 0, tx: art.size.height, ty: 0))
    XCTAssertTrue(rotated.marks.allSatisfy { rotated.rect.contains($0.bounds) })
    XCTAssertEqual(rotated.marks.last?.text, label.text)
  }
}
