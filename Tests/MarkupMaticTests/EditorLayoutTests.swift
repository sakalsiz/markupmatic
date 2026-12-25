import AppKit
import XCTest

@testable import MarkupMatic

final class EditorLayoutTests: XCTestCase {
  private let display = CGRect(x: 0, y: 0, width: 2560, height: 1410)

  func testBlankAndNativeImageSizes() {
    let blank = EditorLayout.frame(
      for: Artwork().pointSize, blank: true, centeredAt: display.center,
      visibleFrame: display, titleHeight: 28)
    XCTAssertEqual(blank.size, CGSize(width: 1338, height: 984))
    XCTAssertEqual(blank.center, display.center)

    for scale: CGFloat in [1, 2] {
      var art = Artwork(pixelScale: scale)
      art.size = CGSize(width: 1600 * scale, height: 900 * scale)
      let frame = EditorLayout.frame(
        for: art.pointSize, blank: false, centeredAt: blank.center, visibleFrame: display,
        titleHeight: 28)
      XCTAssertEqual(frame.size, CGSize(width: 1738, height: 1084))
      XCTAssertEqual(frame.center, blank.center)
    }
  }

  func testOversizeImagesFitSecondaryScreenAndPreserveAspectRatio() {
    let screen = CGRect(x: -1440, y: -280, width: 1440, height: 840)
    for image in [CGSize(width: 5120, height: 2880), CGSize(width: 2000, height: 2700)] {
      let frame = EditorLayout.frame(
        for: image, blank: false, centeredAt: display.center, visibleFrame: screen,
        titleHeight: 28)
      XCTAssertTrue(screen.contains(frame))
      let canvas = CGSize(
        width: frame.width - EditorLayout.rail,
        height: frame.height - 2 * EditorLayout.bar - 28)
      let scale = EditorLayout.fitScale(for: image, in: canvas)
      XCTAssertEqual(image.height * scale, 632, accuracy: 1)
      let requiredWidth = image.width * scale + EditorLayout.rail + EditorLayout.margins.width
      XCTAssertEqual(frame.width, max(EditorLayout.minimum.width, requiredWidth), accuracy: 1)
      XCTAssertLessThan(scale, 1)
      XCTAssertEqual(frame.maxY, screen.maxY - 12)
    }
  }

  func testSmallImagesKeepControlsAccessibleAndBlankUsesLaptopWidth() {
    let laptop = CGRect(x: 90, y: 32, width: 1280, height: 740)
    let small = EditorLayout.frame(
      for: CGSize(width: 30, height: 40), blank: false, centeredAt: .zero, visibleFrame: laptop,
      titleHeight: 28)
    XCTAssertTrue(laptop.contains(small))
    XCTAssertEqual(small.width, EditorLayout.minimum.width)
    XCTAssertEqual(small.height, EditorLayout.minimum.height + 28)
    let blank = EditorLayout.frame(
      for: Artwork().pointSize, blank: true, centeredAt: .zero, visibleFrame: laptop,
      titleHeight: 28)
    XCTAssertEqual(blank, laptop.insetBy(dx: 12, dy: 12))
  }

  @MainActor
  func testWindowFitsNewImageButDoesNotMoveDuringEditsOrZoom() throws {
    _ = NSApplication.shared
    let app = App()
    let editor = Editor(app: app)
    let window = try XCTUnwrap(editor.window)
    let image = try Artwork.raster(CGSize(width: 420, height: 280)) { _ in }
    let art = Artwork(image: image, pixelScale: 2)
    editor.load(art, title: "Small", dirty: true)
    let frame = window.frame
    if let screen = window.screen {
      XCTAssertTrue(screen.visibleFrame.contains(frame))
      XCTAssertEqual(window.contentRect(forFrameRect: frame).size, EditorLayout.minimum)
    }
    XCTAssertEqual(editor.canvas.zoomFactor, 1)
    editor.canvas.zoom(2)
    editor.canvas.beginCrop(.crop)
    editor.canvas.cancelCrop()
    editor.canvas.beginText(editor.canvas.newMark(.text, at: CGPoint(x: 30, y: 50)))
    editor.canvas.editing?.field.string = "Label"
    editor.canvas.finishText()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(editor.canvas.art.marks.count, 1)
    XCTAssertEqual(editor.canvas.zoomFactor, 2)
  }
}
