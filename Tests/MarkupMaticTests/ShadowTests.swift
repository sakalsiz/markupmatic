import AppKit
import XCTest

@testable import MarkupMatic

final class ShadowTests: XCTestCase {
  func testArrowShadowStaysCompactAtEverySizeAndDensity() throws {
    for density: CGFloat in [1, 2] {
      var art = Artwork(pixelScale: density)
      art.size = CGSize(width: 560, height: 200)
      for size in AnnotationSize.allCases {
        var arrow = Mark(tool: .arrow, a: .init(x: 50, y: 100), b: .init(x: 500, y: 100))
        size.apply(to: &arrow, pixelScale: density)
        art.marks = [arrow]
        let pixels = NSBitmapImageRep(cgImage: try art.rendered())
        // Follow a vertical slice through the shaft past the last red pixel.
        let column = try (100..<160).map { try XCTUnwrap(pixels.colorAt(x: 275, y: $0)) }
        let edge = try XCTUnwrap(column.lastIndex { $0.redComponent - $0.blueComponent > 0.5 })
        let shadow = column[(edge + 1)...(edge + 3)].map(\.redComponent)
        XCTAssertLessThan(try XCTUnwrap(shadow.min()), 0.83, "\(size) at \(density)x")
        XCTAssertGreaterThan(column[edge + 6].redComponent, 0.98, "\(size) at \(density)x")
      }
    }
  }

  func testStampRimCastsInwardAndOutwardShadowsInTransparentExportsAndCopies() throws {
    let base = try Artwork.raster(CGSize(width: 350, height: 340)) { _ in }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let center = CGPoint(x: 160, y: 160)
    for density: CGFloat in [1, 2] {
      var art = Artwork(image: base, pixelScale: density)
      var stamp = Mark(
        tool: .stamp, a: center, b: center, text: "Fix", tail: .init(x: -1, y: 0))
      AnnotationSize.medium.apply(to: &stamp, pixelScale: density)
      art.marks = [stamp]
      try Clipboard.write(art, selection: [], to: board)
      for png in [try art.export(.png), try XCTUnwrap(board.data(forType: .png))] {
        let pixels = NSBitmapImageRep(cgImage: try CGImage.read(png))
        let bottom = Int(center.y + stamp.radius)
        let outer = try XCTUnwrap(pixels.colorAt(x: 160, y: bottom + 1))
        XCTAssertGreaterThan(outer.alphaComponent, 0.1)
        XCTAssertLessThan(outer.alphaComponent, 0.4)
        XCTAssertLessThan(outer.redComponent, 0.05)
        XCTAssertEqual(try XCTUnwrap(pixels.colorAt(x: 160, y: bottom + 7)).alphaComponent, 0)
        let inside = Int(ceil(center.y - stamp.radius * 0.61)) + 1
        let inner = try XCTUnwrap(pixels.colorAt(x: 160, y: inside))
        XCTAssertEqual(inner.alphaComponent, 1)
        XCTAssertLessThan(inner.redComponent, 0.9)
        XCTAssertEqual(inner.redComponent, inner.greenComponent, accuracy: 0.02)
      }
    }
  }

  @MainActor
  func testNewLabelExportsWithShadowAndPlainModeOnlyAffectsThatLabel() throws {
    _ = NSApplication.shared
    var art = Artwork()
    art.size = CGSize(width: 180, height: 110)
    let canvas = Canvas(frame: art.rect)
    canvas.load(art, dirty: false)
    canvas.choose(.text)
    try canvas.click(.init(x: 24, y: 50))
    let field = try XCTUnwrap(canvas.editing?.field)
    field.string = "H"
    canvas.finishText()
    func hasShadow(_ image: Artwork) throws -> Bool {
      let pixels = NSBitmapImageRep(cgImage: try image.rendered())
      for y in 0..<pixels.pixelsHigh {
        for x in 0..<pixels.pixelsWide {
          let c = try XCTUnwrap(pixels.colorAt(x: x, y: y))
          if c.redComponent < 0.92 && abs(c.redComponent - c.blueComponent) < 0.02 {
            return true
          }
        }
      }
      return false
    }
    XCTAssertTrue(try hasShadow(canvas.art))
    canvas.selected = [0]
    canvas.toggleOutline()
    XCTAssertFalse(try hasShadow(canvas.art))
    XCTAssertTrue(canvas.newMark(.text, at: .zero).outlined)
  }
}
