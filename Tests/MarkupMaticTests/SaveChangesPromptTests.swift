import AppKit
import XCTest

@testable import MarkupMatic

final class SaveChangesPromptTests: XCTestCase {
  @MainActor
  private final class ButtonRecorder: NSObject {
    var clicks: [String] = []
    @objc func record(_ button: NSButton) { clicks.append(button.title) }
  }

  private func key(
    _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], text: String = "",
    repeated: Bool = false
  ) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
        context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeated,
        keyCode: code))
  }

  @MainActor
  func testTabAndArrowsCycleFocusAndVisibleDefaultTogether() throws {
    _ = NSApplication.shared
    let prompt = SaveChangesPrompt(fileName: "Sample")
    let alert = prompt.alert
    alert.layout()
    let buttons = alert.buttons
    XCTAssertEqual(buttons.map(\.title), ["Save", "Discard", "Cancel"])
    XCTAssertEqual(buttons[0].keyEquivalent, "\r")
    XCTAssertEqual(buttons[1].keyEquivalent, "d")
    XCTAssertEqual(buttons[1].keyEquivalentModifierMask, .command)
    XCTAssertTrue(buttons[1].hasDestructiveAction)
    XCTAssertEqual(buttons[2].keyEquivalent, "\u{1b}")
    for (key, index) in [
      (try key(48), 1), (try key(125), 2), (try key(124), 0),
      (try key(48, .shift), 2), (try key(123), 1), (try key(126), 0),
    ] {
      XCTAssertTrue(prompt.handle(key))
      XCTAssertTrue(alert.window.firstResponder === buttons[index])
      XCTAssertTrue(alert.window.defaultButtonCell === buttons[index].cell)
    }
  }

  @MainActor
  func testConfirmAndDirectShortcutsActivateOnlyTheIntendedButton() throws {
    _ = NSApplication.shared
    let prompt = SaveChangesPrompt(fileName: "Sample")
    let recorder = ButtonRecorder()
    prompt.alert.layout()
    for button in prompt.alert.buttons {
      button.target = recorder
      button.action = #selector(ButtonRecorder.record(_:))
    }
    // Exercise the buttons without dismissing a window or writing a file.
    XCTAssertTrue(try prompt.handle(key(36)))  // Return defaults to Save.
    XCTAssertTrue(try prompt.handle(key(48)))
    XCTAssertTrue(try prompt.handle(key(49)))  // Space on Discard.
    XCTAssertTrue(try prompt.handle(key(125)))
    XCTAssertTrue(try prompt.handle(key(76)))  // Keypad Enter on Cancel.
    XCTAssertEqual(recorder.clicks, ["Save", "Discard", "Cancel"])

    recorder.clicks.removeAll()
    XCTAssertTrue(try prompt.handle(key(126)))  // Leave Discard focused.
    XCTAssertTrue(try prompt.handle(key(53)))
    XCTAssertTrue(try prompt.handle(key(1, .command, text: "s")))
    XCTAssertTrue(try prompt.handle(key(2, .command, text: "d")))
    XCTAssertTrue(try prompt.handle(key(2, .command, text: "d", repeated: true)))
    XCTAssertTrue(try prompt.handle(key(36, repeated: true)))
    XCTAssertEqual(recorder.clicks, ["Cancel", "Save", "Discard"])
  }

  @MainActor
  func testPromptDoesNotInterceptUnrelatedShortcutsOrRepeatAnActivation() throws {
    _ = NSApplication.shared
    let prompt = SaveChangesPrompt(fileName: "Sample")
    XCTAssertFalse(try prompt.handle(key(2, text: "d")))
    XCTAssertFalse(try prompt.handle(key(2, [.command, .shift], text: "D")))
    XCTAssertFalse(try prompt.handle(key(48, .control)))
    XCTAssertFalse(try prompt.handle(key(124, .option)))
    XCTAssertTrue(try prompt.handle(key(2, .command, text: "d", repeated: true)))
    XCTAssertTrue(try prompt.handle(key(36, repeated: true)))
    XCTAssertTrue(try prompt.handle(key(49, repeated: true)))
  }
}
