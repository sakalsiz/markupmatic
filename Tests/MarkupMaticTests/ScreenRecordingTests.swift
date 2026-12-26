import AppKit
import ScreenCaptureKit
import XCTest

@testable import MarkupMatic

final class ScreenRecordingTests: XCTestCase {
  func testARequestIsOnlyNeededOnceAndTheSwitchIsAlwaysRechecked() {
    var allowed = true
    var prompts = 0
    var access = ScreenRecordingAccess()
    access.check = { allowed }
    access.request = {
      prompts += 1
      return false
    }
    XCTAssertTrue(access.authorizeCapture())
    XCTAssertEqual(prompts, 0)
    allowed = false
    for _ in CaptureMode.allCases { XCTAssertFalse(access.authorizeCapture()) }
    XCTAssertEqual(prompts, 1)
    allowed = true
    XCTAssertTrue(access.authorizeCapture())
    allowed = false
    XCTAssertFalse(access.authorizeCapture())
    XCTAssertEqual(prompts, 1)
  }

  func testOnlyPermissionErrorsRouteToTheGuide() {
    let denied = SCStreamError.Code.userDeclined.rawValue
    XCTAssertTrue(ScreenRecordingAccess.denied(NSError(domain: SCStreamErrorDomain, code: denied)))
    XCTAssertFalse(ScreenRecordingAccess.denied(NSError(domain: NSCocoaErrorDomain, code: denied)))
    XCTAssertFalse(
      ScreenRecordingAccess.denied(
        NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.invalidParameter.rawValue)))
  }

  @MainActor
  func testScreenshotConfigurationDisablesSystemAudioAndMicrophone() {
    let config = Capture.screenshotConfiguration()
    XCTAssertFalse(config.capturesAudio)
    #if compiler(>=6.0)
      if #available(macOS 15.0, *) { XCTAssertFalse(config.captureMicrophone) }
    #endif
  }

  @MainActor
  func testGuideStaysAvailableAndRequiresAnExplicitRetryForEveryMode() {
    _ = NSApplication.shared
    var allowed = false
    var opened = 0
    var retries: [CaptureMode] = []
    let guide = ScreenRecordingGuide(
      check: { allowed },
      openSettings: {
        opened += 1
        return true
      },
      retry: { retries.append($0) })
    XCTAssertFalse(guide.hidesOnDeactivate)
    XCTAssertFalse(guide.isReleasedWhenClosed)
    XCTAssertEqual(guide.level, .floating)
    for (index, mode) in CaptureMode.allCases.enumerated() {
      allowed = false
      guide.configure(for: mode, declined: false)
      XCTAssertEqual(guide.status, .waiting)
      guide.primaryAction()
      XCTAssertEqual(opened, index + 1)
      guide.secondaryAction()
      XCTAssertEqual(guide.status, .stillOff)
      allowed = true
      guide.refreshAccess()
      XCTAssertEqual(guide.status, .ready)
      XCTAssertEqual(retries.count, index)
      guide.primaryAction()
      XCTAssertEqual(retries.last, mode)
      guide.close()
    }
    XCTAssertEqual(retries, CaptureMode.allCases)
  }

  @MainActor
  func testKeyboardCanRecheckAndActivateOnlyTheFocusedButton() throws {
    _ = NSApplication.shared
    var allowed = false
    var opened = 0
    var snapshots: [CaptureMode] = []
    let guide = ScreenRecordingGuide(
      check: { allowed },
      openSettings: {
        opened += 1
        return true
      },
      retry: { snapshots.append($0) })
    defer { guide.close() }
    guide.configure(for: .window, declined: false)
    func press(_ key: UInt16, _ flags: NSEvent.ModifierFlags = []) throws {
      let event = try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
          context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
          keyCode: key))
      guide.sendEvent(event)
    }
    try press(48, .shift)
    XCTAssertEqual((guide.firstResponder as? NSButton)?.title, "Check Again")
    try press(49)
    XCTAssertEqual(guide.status, .stillOff)
    try press(124)
    XCTAssertEqual((guide.firstResponder as? NSButton)?.title, "Open System Settings")
    try press(36)
    XCTAssertEqual(opened, 1)
    allowed = true
    guide.refreshAccess()
    XCTAssertTrue(snapshots.isEmpty)
    XCTAssertEqual((guide.firstResponder as? NSButton)?.title, "Window Snapshot")
    try press(36)
    XCTAssertEqual(snapshots, [.window])
  }

  @MainActor
  func testDeclinedCaptureAndSettingsFailureKeepRecoveryActionsAvailable() {
    _ = NSApplication.shared
    var allowed = true
    let guide = ScreenRecordingGuide(
      check: { allowed }, openSettings: { false }, retry: { _ in XCTFail("Unexpected capture") })
    guide.configure(for: .window, declined: true)
    guide.refreshAccess()
    XCTAssertEqual(guide.status, .stillOff)
    guide.primaryAction()
    guide.refreshAccess()
    XCTAssertEqual(guide.status, .linkFailed)
    guide.secondaryAction()
    XCTAssertEqual(guide.status, .ready)
    // The user can revoke access between the last refresh and pressing Retry.
    allowed = false
    guide.primaryAction()
    XCTAssertEqual(guide.status, .waiting)
    guide.close()
    // Opening the manual guide must not resume a canceled capture.
    allowed = true
    guide.configure(for: nil, declined: false)
    XCTAssertEqual(guide.status, .ready)
    guide.primaryAction()
  }

  @MainActor
  func testDraggingPublishesOnlyTheRunningAppAsAFileURL() throws {
    _ = NSApplication.shared
    let url = URL(fileURLWithPath: "/Applications/MarkupMatic Test.app", isDirectory: true)
    let tile = CaptureAppTile(application: url)
    tile.frame = CGRect(x: 0, y: 0, width: 100, height: 112)
    let drag = try XCTUnwrap(tile.draggingItem())
    XCTAssertTrue(tile.bounds.contains(drag.draggingFrame))
    let writer = try XCTUnwrap(drag.item as? NSPasteboardWriting)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(board.writeObjects([writer]))
    let files = board.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    XCTAssertEqual(files as? [URL], [url])
    tile.canDrag = false
    XCTAssertNil(tile.draggingItem())
    XCTAssertNil(CaptureAppTile(application: url.deletingLastPathComponent()).draggingItem())
  }

  func testGuideFitsBelowSettingsAndMovesBesideItOnShortDisplays() {
    let size = CGSize(width: 472, height: 212)
    let desktop = CGRect(x: 0, y: 32, width: 2560, height: 1380)
    let settings = CGRect(x: 860, y: 380, width: 840, height: 680)
    func place(_ window: CGRect?, on display: CGRect) -> CGRect {
      let origin = ScreenRecordingSettings.origin(for: size, near: window, in: display)
      let guide = CGRect(origin: origin, size: size)
      XCTAssertTrue(display.contains(guide))
      return guide
    }
    let below = place(settings, on: desktop)
    XCTAssertEqual(below.midX, settings.midX)
    XCTAssertEqual(below.maxY, settings.minY - 12)
    XCTAssertEqual(ScreenRecordingSettings.arrow(from: below, to: settings), "arrow.up")

    let laptop = CGRect(x: -1440, y: -180, width: 1440, height: 810)
    let left = CGRect(x: -1400, y: -146, width: 830, height: 740)
    let right = left.offsetBy(dx: 530, dy: 0)
    let beside = place(left, on: laptop)
    XCTAssertEqual(beside.minX, left.maxX + 12)
    XCTAssertEqual(ScreenRecordingSettings.arrow(from: beside, to: left), "arrow.left")
    XCTAssertEqual(place(right, on: laptop).maxX, right.minX - 12)
    XCTAssertLessThan(place(laptop, on: laptop).maxX, laptop.midX)
    XCTAssertEqual(place(nil, on: laptop).midX, laptop.midX)
    XCTAssertEqual(
      ScreenRecordingSettings.desktopFrame(
        for: CGRect(x: -1440, y: 810, width: 1440, height: 810), primaryTop: 1440), laptop)
  }
}
