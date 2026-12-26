import AppKit

@MainActor
final class SaveChangesPrompt {
  let alert = NSAlert()

  init(fileName: String) {
    alert.messageText = "Save changes to “" + fileName + "”?"
    alert.informativeText = "Save an editable project to keep the source image and annotations."
    alert.addButton(withTitle: "Save")
    let discard = alert.addButton(withTitle: "Discard")
    discard.hasDestructiveAction = true
    discard.keyEquivalent = "d"
    discard.keyEquivalentModifierMask = .command
    alert.addButton(withTitle: "Cancel")
  }

  func run() -> NSApplication.ModalResponse {
    // Limit our key handling to this alert, never the following save panel.
    let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
      guard event.window === alert.window else { return event }
      return handle(event) ? nil : event
    }
    defer { if let monitor { NSEvent.removeMonitor(monitor) } }
    return alert.runModal()
  }

  func handle(_ event: NSEvent) -> Bool {
    let buttons = alert.buttons
    func activate(_ index: Int) {
      // A held shortcut must never discard the next document during Quit.
      if !event.isARepeat { buttons[index].performClick(nil) }
    }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if flags == .command {
      switch event.charactersIgnoringModifiers?.lowercased() {
      case "s": activate(0)
      case "d", "\u{7f}": activate(1)
      case ".": activate(2)
      default: return false
      }
      return true
    }
    if flags.isEmpty && event.keyCode == 53 {
      activate(2)
      return true
    }
    return alert.window.navigateButtons(buttons, with: event)
  }
}
