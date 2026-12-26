import AppKit

extension NSWindow {
  // macOS can skip all buttons when Keyboard Navigation is off. Keep the
  // selected control, visible default and Return action together in our dialogs.
  func navigateButtons(_ buttons: [NSButton], with event: NSEvent) -> Bool {
    guard event.type == .keyDown else { return false }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard flags.isEmpty || (flags == .shift && event.keyCode == 48) else { return false }
    let active = buttons.filter { $0.isEnabled && !$0.isHidden }
    guard !active.isEmpty else { return false }
    let focus = active.firstIndex { $0 === firstResponder } ?? 0
    switch event.keyCode {
    case 48, 123...126:  // Tab, Shift-Tab and the four arrow keys
      let backwards = flags.contains(.shift) || event.keyCode == 123 || event.keyCode == 126
      let next = active[(focus + (backwards ? -1 : 1) + active.count) % active.count]
      if makeFirstResponder(next) {
        defaultButtonCell = next.cell as? NSButtonCell
      }
    case 36, 49, 76:  // Return, Space, Enter
      if !event.isARepeat { active[focus].performClick(nil) }
    default: return false
    }
    return true
  }
}
