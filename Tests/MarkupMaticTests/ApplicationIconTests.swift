import AppKit
import XCTest

@testable import MarkupMatic

final class ApplicationIconTests: XCTestCase {
  func testUnbundledExecutableUsesTheSameArtwork() throws {
    let icon = ApplicationIcon.image(in: Bundle(for: Self.self))
    let rep = try XCTUnwrap(icon.representations.first as? NSBitmapImageRep)
    XCTAssertEqual(rep.pixelsWide, 1024)
    XCTAssertEqual(icon.size, NSSize(width: 512, height: 512))
    let arrow = try XCTUnwrap(rep.colorAt(x: 512, y: 512))
    XCTAssertGreaterThan(arrow.redComponent - arrow.greenComponent, 0.5)
  }

  func testScreenshotAndArrowRemainDistinctAtEveryIconSize() throws {
    for pixels in [16, 32, 64, 128, 256, 512, 1024] {
      let bitmap = ApplicationIcon.bitmap(pixels: pixels)
      XCTAssertEqual(bitmap.pixelsWide, pixels)
      XCTAssertEqual(bitmap.pixelsHigh, pixels)
      let corner = try XCTUnwrap(bitmap.colorAt(x: 0, y: 0))
      let paper = try XCTUnwrap(bitmap.colorAt(x: pixels * 3 / 10, y: pixels / 2))
      let arrow = try XCTUnwrap(bitmap.colorAt(x: pixels / 2, y: pixels / 2))
      XCTAssertLessThan(corner.alphaComponent, 0.1)
      XCTAssertGreaterThan(paper.blueComponent, 0.75)
      XCTAssertGreaterThan(arrow.redComponent, 0.8)
      XCTAssertGreaterThan(paper.greenComponent - arrow.greenComponent, 0.5)
    }
  }
}
