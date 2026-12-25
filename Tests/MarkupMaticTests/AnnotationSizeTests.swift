import AppKit
import ImageIO
import XCTest

@testable import MarkupMatic

final class AnnotationSizeTests: XCTestCase {
  private let a = CGPoint(x: 50, y: 100)
  private let b = CGPoint(x: 500, y: 100)

  private func styled(_ tool: Tool, _ size: AnnotationSize, scale: CGFloat) -> Mark {
    var mark = Mark(tool: tool, a: a, b: b, rgb: 0xff0000)
    size.apply(to: &mark, pixelScale: scale)
    return mark
  }

  // Sum partial pixels at the edges too. A 1 px stroke on a pixel boundary
  // covers half of each of two rows when antialiasing is enabled.
  private func inkWidth(_ image: CGImage, at x: Int) -> CGFloat {
    let pixels = NSBitmapImageRep(cgImage: image)
    // Read channel samples directly. NSColor conversions can change midtones.
    var samples = [Int](repeating: 0, count: pixels.samplesPerPixel)
    var coverage: CGFloat = 0
    for y in 0..<image.height {
      pixels.getPixel(&samples, atX: x, y: y)
      coverage += CGFloat(samples[0] - samples[2]) / 255
    }
    return coverage
  }

  func testFiveSizesInExportedPixels() throws {
    for scale: CGFloat in [1, 2] {
      for (size, expected) in zip(AnnotationSize.allCases, [1, 3, 7, 15, 31]) {
        let width = CGFloat(expected) * scale
        for tool: Tool in [.line, .marker, .rectangle, .rounded, .ellipse, .highlight] {
          let mark = styled(tool, size, scale: scale)
          XCTAssertEqual(mark.thickness, tool == .highlight ? 2 * width : width, accuracy: 0.001)
          XCTAssertEqual(AnnotationSize.nearest(to: mark, pixelScale: scale), size)
        }
        var art = Artwork(pixelScale: scale)
        art.size = CGSize(width: 550, height: 200)
        art.marks = [styled(.line, size, scale: scale)]
        let image = try CGImage.read(art.export(.png))
        XCTAssertEqual(inkWidth(image, at: 275), width, accuracy: 0.03)
      }
    }
  }

  func testTaperAndShortArrowLimit() throws {
    for scale: CGFloat in [1, 2] {
      let heads: [CGFloat] =
        scale == 1 ? [21.25, 32.5, 43.75, 55, 83.125] : [32.5, 55, 77.5, 100, 156.25]
      let centers: [CGFloat] =
        scale == 1 ? [5.6, 7.6, 10.3, 13.4, 21.7] : [7.4, 12.8, 18.6, 24.7, 41.0]
      for (i, size) in AnnotationSize.allCases.enumerated() {
        var mark = styled(.arrow, size, scale: scale)
        mark.b.x = a.x + 450 * scale
        XCTAssertEqual(mark.path.bounds.height, heads[i], accuracy: 0.01)
        let center = Int((a.x + mark.b.x) / 2)
        var art = Artwork(pixelScale: scale)
        art.size = CGSize(width: 1000, height: 200)
        art.marks = [mark]
        let width = try inkWidth(art.rendered(), at: center)
        XCTAssertEqual(width, centers[i], accuracy: 0.3, "\(size) at \(scale)x")
        mark.b.x = a.x + 40
        XCTAssertEqual(mark.path.bounds.height, 12.2, accuracy: 0.01)
        XCTAssertTrue(mark.hits(a + CGPoint(x: 20, y: 0), tolerance: 0))
      }
    }
  }

  func testImageDensitySurvivesClipboardProjectAndCrop() throws {
    let raster = try Artwork.raster(CGSize(width: 256, height: 120)) { _ in }
    let art = Artwork(image: raster, pixelScale: 2)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    try Clipboard.write(art, selection: [], to: board)
    guard case .image(let pasted) = try Clipboard.read(board) else { return XCTFail() }
    XCTAssertEqual(pasted.size, art.size)
    XCTAssertEqual(pasted.pointSize, CGSize(width: 128, height: 60))
    XCTAssertEqual(pasted.pixelScale, 2)
    let tiff = try XCTUnwrap(board.data(forType: .tiff))
    XCTAssertEqual(try Artwork(data: tiff).pixelScale, 2)
    let crop = try pasted.framed(CGRect(x: 4, y: 4, width: 180, height: 96))
    let reopened = try Artwork.openProject(crop.project())
    XCTAssertEqual(reopened.pixelScale, 2)
    XCTAssertEqual(reopened.size, crop.size)
    XCTAssertEqual(try reopened.resized(width: "90").pixelScale, 2)
    for format: Format in [.png, .jpg, .tiff] {
      let roundTrip = try Artwork(data: reopened.export(format))
      XCTAssertEqual(roundTrip.size, crop.size)
      XCTAssertEqual(roundTrip.pixelScale, 2, format.rawValue)
    }
  }

  @MainActor
  func testEditablePasteKeepsTheVisualScaleBetweenDensities() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var standard = Artwork()
    standard.marks = [.line, .arrow, .highlight].map { styled($0, .largest, scale: 1) }
    let retina = Canvas(frame: .zero)
    retina.load(Artwork(pixelScale: 2), dirty: false)
    try Clipboard.write(standard, selection: IndexSet(integersIn: 0..<3), to: board)
    XCTAssertTrue(retina.accept(board))
    for (original, doubled) in zip(standard.marks, retina.art.marks) {
      XCTAssertEqual(doubled.width, original.width * 2)
      XCTAssertEqual(doubled.path.bounds.width, original.path.bounds.width * 2, accuracy: 0.01)
      XCTAssertEqual(doubled.path.bounds.height, original.path.bounds.height * 2, accuracy: 0.01)
    }
    XCTAssertTrue(retina.copyMarks(false, to: board))
    let destination = Canvas(frame: .zero)
    destination.load(Artwork(), dirty: false)
    XCTAssertTrue(destination.accept(board))
    XCTAssertEqual(destination.art.marks.map(\.width), standard.marks.map(\.width))
    XCTAssertEqual(destination.art.marks[1].arrowTailRatio, standard.marks[1].arrowTailRatio)
  }

  func testOnlySymmetricRetinaDPIChangesScale() throws {
    let raster = try Artwork.raster(CGSize(width: 100, height: 60)) { _ in }
    for (x, y, expected) in [(72, 72, 1), (144, 144, 2), (144, 72, 1), (300, 300, 1)] {
      let data = NSMutableData()
      let dest = try XCTUnwrap(
        CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
      let dpi = [kCGImagePropertyDPIWidth: x, kCGImagePropertyDPIHeight: y]
      CGImageDestinationAddImage(dest, raster, dpi as CFDictionary)
      XCTAssertTrue(CGImageDestinationFinalize(dest))
      let image = try Artwork(data: data as Data)
      XCTAssertEqual(image.pixelScale, CGFloat(expected))
      XCTAssertEqual(image.size, raster.pixelSize)
    }
  }

  func testOlderProjectsKeepOriginalWidthsAndArrowContour() throws {
    let mark = Mark(tool: .arrow, a: a, b: b, width: 6)
    var art = Artwork()
    art.marks = [mark, Mark(tool: .highlight, a: a, b: b, width: 6)]
    let data = try art.project()
    let archive = try XCTUnwrap(
      PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    XCTAssertNil(archive["pixelScale"])
    let reopened = try Artwork.openProject(data)
    XCTAssertEqual(reopened.pixelScale, 1)
    XCTAssertEqual(reopened.marks, art.marks)
    XCTAssertEqual(reopened.marks[0].path.bounds.height, 6 * 8.5 * 0.94, accuracy: 0.001)
    XCTAssertEqual(reopened.marks[1].thickness, 21)
    var updated = reopened
    AnnotationSize.large.apply(to: &updated.marks[0], pixelScale: 1)
    XCTAssertEqual(try Artwork.openProject(updated.project()).marks, updated.marks)
  }

  @MainActor
  func testMixedSelectionUndoAndRememberedSize() throws {
    _ = NSApplication.shared
    let suite = "MarkupMaticTests." + UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let canvas = Canvas(frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
    canvas.sizes = SizePreferences(defaults: prefs)
    var art = Artwork(pixelScale: 2)
    art.marks = [.line, .highlight, .arrow].map { styled($0, .small, scale: 2) }
    canvas.load(art, dirty: false)
    XCTAssertEqual(canvas.activeSize, .largest)
    XCTAssertEqual(canvas.sizes[.text], .medium)
    canvas.zoom(1)
    XCTAssertEqual(canvas.scale, 0.5)
    canvas.zoom(0.25)
    XCTAssertEqual(canvas.zoomFactor, 0.25)
    canvas.selected = IndexSet(integersIn: 0..<3)
    canvas.setSize(.large)
    XCTAssertEqual(canvas.art.marks[0].width, 30)
    XCTAssertEqual(canvas.art.marks[1].thickness, 60, accuracy: 0.001)
    XCTAssertEqual(canvas.art.marks[2].path.bounds.height, 100, accuracy: 0.001)
    XCTAssertEqual(canvas.sizes[.stamp], .medium)
    canvas.edits.undo()
    XCTAssertEqual(canvas.art.marks, art.marks)
    canvas.selected = [0]
    XCTAssertEqual(canvas.activeSize, .small)
    canvas.load(Artwork(), dirty: false)
    XCTAssertEqual(canvas.activeSize, .large)
    XCTAssertEqual(SizePreferences(defaults: prefs)[.marker], .large)
    XCTAssertFalse(canvas.dirty)
    canvas.beginText(Mark(tool: .text, a: a, b: a, text: "Note"))
    canvas.setSize(.small)
    XCTAssertEqual(canvas.editing?.mark.font.pointSize, 18)
    XCTAssertEqual(canvas.sizes[.arrow], .large)
    XCTAssertEqual(canvas.sizes[.text], .small)
  }
}
