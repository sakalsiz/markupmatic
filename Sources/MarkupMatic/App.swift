import AppKit
import UniformTypeIdentifiers

@main
@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuItemValidation {
  static func main() {
    let application = NSApplication.shared
    let delegate = App()
    application.setActivationPolicy(.regular)
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
  }

  var editors: [Editor] = []
  lazy var capture = Capture(self)
  let captureMenu = NSMenu(title: "Capture")
  private let updates = Updates()
  private var statusItem: NSStatusItem?
  var current: Editor? {
    (NSApp.keyWindow?.windowController as? Editor)
      ?? (NSApp.mainWindow?.windowController as? Editor)
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.applicationIconImage = ApplicationIcon.image()
    UserDefaults.standard.register(defaults: ["delay": 5])
    buildMenus()
    if editors.isEmpty { _ = create() }
    NSApp.activate(ignoringOtherApps: true)
    updateStatusItem()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag { _ = create() }
    return true
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    for e in editors where !e.canClose() { return .terminateCancel }
    return .terminateNow
  }
  func application(_ sender: NSApplication, open urls: [URL]) {
    openFiles(urls)
  }
  @discardableResult func openFiles(_ urls: [URL], in receiver: Editor? = nil) -> Bool {
    var opened = false
    for url in urls {
      do {
        try open(url, in: receiver)
        opened = true
      } catch { NSAlert(error: error).runModal() }
    }
    return opened
  }
  private func create(show: Bool = true) -> Editor {
    let e = Editor(app: self, relativeTo: current?.window)
    editors.append(e)
    if show { e.showWindow(nil) }
    return e
  }
  private func destination(_ receiver: Editor?) -> Editor {
    // A Finder drop can arrive while another window (or another app) is key.
    let target = receiver ?? current ?? editors.first { $0.canvas.pristine }
    if let target, target.canvas.pristine { return target }
    // Size the document before its first paint, without showing an empty window first.
    return create(show: false)
  }
  func receive(_ art: Artwork, title: String, in receiver: Editor? = nil) {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
    let e = destination(receiver)
    e.load(art, title: title + " " + formatter.string(from: Date()), dirty: true)
    e.showWindow(nil)
  }
  @objc func customColor(_ panel: NSColorPanel) { current?.setColor(panel.color.rgb) }

  func owner(of url: URL) -> Editor? {
    let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
    return editors.first { editor in
      guard let openURL = editor.projectURL else { return false }
      let other = openURL.standardizedFileURL.resolvingSymlinksInPath()
      if other == canonical { return true }
      guard
        let a = try? canonical.resourceValues(forKeys: [.fileResourceIdentifierKey])
          .fileResourceIdentifier,
        let b = try? other.resourceValues(forKeys: [.fileResourceIdentifierKey])
          .fileResourceIdentifier
      else { return false }
      return a.isEqual(b)
    }
  }
  private func open(_ url: URL, in receiver: Editor?) throws {
    guard url.isFileURL else { throw ImageError.unsupported }
    if let existing = owner(of: url) {
      existing.window?.makeKeyAndOrderFront(nil)
      return
    }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let project = url.pathExtension.lowercased() == "markupmatic"
    let art = try project ? Artwork.openProject(data) : Artwork(data: data)
    let e = destination(receiver)
    e.load(
      art, title: url.deletingPathExtension().lastPathComponent, dirty: false,
      project: project ? url : nil)
    e.showWindow(nil)
  }
  func pickFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes =
      Format.allCases.map(\.type) + [.webP, UTType(filenameExtension: "markupmatic") ?? .data]
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { application(NSApp, open: panel.urls) }
  }

  private func updateStatusItem() {
    if UserDefaults.standard.bool(forKey: "menuBar") {
      if statusItem == nil {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
          systemSymbolName: "viewfinder", accessibilityDescription: "MarkupMatic")
        let menu = captureMenu.copy() as! NSMenu
        menu.addItem(.separator())
        menu.addItem(withTitle: "New Window", action: #selector(command(_:)), keyEquivalent: "")
          .target = self
        menu.addItem(
          withTitle: "Quit MarkupMatic", action: #selector(NSApplication.terminate(_:)),
          keyEquivalent: "")
        item.menu = menu
        statusItem = item
      }
    } else if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
  }

  private func buildMenus() {
    let bar = NSMenu()
    func menu(_ title: String, _ existing: NSMenu? = nil) -> NSMenu {
      let node = NSMenuItem()
      bar.addItem(node)
      let result = existing ?? NSMenu(title: title)
      node.submenu = result
      return result
    }
    func add(
      _ menu: NSMenu, _ title: String, _ key: String = "",
      _ flags: NSEvent.ModifierFlags = [.command],
      _ action: Selector? = nil
    ) {
      let item = menu.addItem(
        withTitle: title, action: action ?? #selector(command(_:)), keyEquivalent: key)
      if action == nil { item.target = self }
      item.keyEquivalentModifierMask = flags
    }
    let shift: NSEvent.ModifierFlags = [.shift, .command]
    let opt: NSEvent.ModifierFlags = [.option, .command]
    let app = menu("MarkupMatic")
    add(app, "About MarkupMatic", "", [], #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
    updates.install(in: app)
    add(app, "Settings…", ",")
    app.addItem(.separator())
    add(app, "Hide MarkupMatic", "h", .command, #selector(NSApplication.hide(_:)))
    add(app, "Quit MarkupMatic", "q", .command, #selector(NSApplication.terminate(_:)))
    let file = menu("File")
    add(file, "New Window", "n")
    add(file, "Open…", "o")
    add(file, "Close", "w", .command, #selector(NSWindow.performClose(_:)))
    file.addItem(.separator())
    add(file, "Save Project…", "s")
    add(file, "Save Project As…", "s", shift)
    add(file, "Export…", "e")
    add(file, "Print…", "p")
    let edit = menu("Edit")
    add(edit, "Undo", "z")
    add(edit, "Redo", "z", shift)
    edit.addItem(.separator())
    add(edit, "Cut", "x", .command, #selector(NSText.cut(_:)))
    add(edit, "Copy", "c", .command, #selector(NSText.copy(_:)))
    add(edit, "Copy Image", "c", shift)
    add(edit, "Paste", "v", .command, #selector(NSText.paste(_:)))
    add(edit, "Select All", "a", .command, #selector(NSResponder.selectAll(_:)))
    add(edit, "Clear All Annotations")
    let view = menu("View")
    add(view, "Zoom In", "=")
    add(view, "Zoom Out", "-")
    add(view, "Actual Size", "1")
    add(view, "Fit in Window", "0")
    add(
      view, "Enter Full Screen", "f", [.control, .command], #selector(NSWindow.toggleFullScreen(_:))
    )
    let image = menu("Image")
    add(image, "Resize…")
    add(image, "Flip", "f", shift)
    add(image, "Rotate Clockwise", "r")
    add(image, "Rotate Counterclockwise", "r", shift)
    for side in ["Top", "Right", "Bottom", "Left"] { add(image, "Expand " + side) }
    let tools = menu("Tools")
    for tool in Tool.allCases {
      add(tools, tool.rawValue, tool.key, opt)
    }
    tools.addItem(.separator())
    for size in AnnotationSize.allCases {
      add(tools, "Size \(size.rawValue)", String(size.rawValue), opt)
    }
    add(tools, "Text Outline")
    let cap = menu("Capture", captureMenu)
    add(cap, CaptureMode.region.rawValue, "5", shift)
    add(cap, CaptureMode.previous.rawValue, "5", [.option, .shift, .command])
    add(cap, CaptureMode.timed.rawValue, "5", [.control, .shift, .command])
    add(cap, CaptureMode.display.rawValue, "6", shift)
    add(cap, CaptureMode.window.rawValue, "w", shift)
    add(cap, CaptureMode.menu.rawValue, "u", shift)
    cap.addItem(.separator())
    add(cap, ScreenRecordingGuide.menuTitle)
    let windows = menu("Window")
    add(windows, "Minimize", "m", .command, #selector(NSWindow.performMiniaturize(_:)))
    add(windows, "Zoom", "", [], #selector(NSWindow.performZoom(_:)))
    NSApp.windowsMenu = windows
    let help = menu("Help")
    help.addItem(
      withTitle: "MarkupMatic Support", action: #selector(openSupport), keyEquivalent: ""
    )
    .target = self
    help.addItem(
      withTitle: "Privacy Policy", action: #selector(openPrivacyPolicy), keyEquivalent: ""
    )
    .target = self
    NSApp.helpMenu = help
    NSApp.mainMenu = bar
  }
  @objc private func openSupport() {
    NSWorkspace.shared.open(
      URL(string: "https://github.com/sakalsiz/markupmatic/blob/main/SUPPORT.md")!)
  }

  @objc private func openPrivacyPolicy() {
    NSWorkspace.shared.open(
      URL(string: "https://github.com/sakalsiz/markupmatic/blob/main/PRIVACY.md")!)
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(openSupport) || item.action == #selector(openPrivacyPolicy) {
      return true
    }
    if item.title == CaptureMode.previous.rawValue { return capture.canRepeat }
    if CaptureMode(rawValue: item.title) != nil
      || ["New Window", "Open…", "Settings…", ScreenRecordingGuide.menuTitle].contains(item.title)
    {
      return true
    }
    guard let e = current else { return false }
    if e.canvas.draggingMark { return false }
    let text = e.window?.firstResponder as? NSTextView
    if e.canvas.cropSession != nil {
      if item.title == "Undo" { return text?.undoManager?.canUndo ?? false }
      if item.title == "Redo" { return text?.undoManager?.canRedo ?? false }
      if item.title.hasPrefix("Size ") || item.title.hasPrefix("Expand ")
        || [
          "Clear All Annotations", "Text Outline", "Flip", "Rotate Clockwise",
          "Rotate Counterclockwise", "Zoom In", "Zoom Out", "Actual Size", "Fit in Window",
        ].contains(item.title)
      {
        return false
      }
    }
    let undo = text?.undoManager ?? e.canvas.edits
    if item.title == "Undo" { return undo.canUndo }
    if item.title == "Redo" { return undo.canRedo }
    if item.title == Tool.mosaic.rawValue { return e.canvas.art.base != nil }
    return true
  }
  @objc func command(_ item: NSMenuItem) {
    let name = item.title
    current?.canvas.cancelGesture()
    if let mode = CaptureMode(rawValue: name) {
      NSApp.activate(ignoringOtherApps: true)
      capture.start(mode)
      return
    }
    switch name {
    case ScreenRecordingGuide.menuTitle:
      NSApp.activate(ignoringOtherApps: true)
      capture.showAccessGuide()
      return
    case "New Window":
      _ = create()
      return
    case "Open…":
      pickFile()
      return
    case "Settings…":
      settings()
      return
    default: break
    }
    guard let e = current else { return }
    let c = e.canvas
    let undo = (e.window?.firstResponder as? NSTextView)?.undoManager ?? c.edits
    if name == "Undo" {
      undo.undo()
      return
    }
    if name == "Redo" {
      undo.redo()
      return
    }
    if name == "Text Outline" {
      c.toggleOutline()
      return
    }
    if !name.hasPrefix("Size ") { c.finishText() }
    if let t = Tool(rawValue: name) {
      e.select(t)
      return
    }
    if name.hasPrefix("Size "), let n = Int(name.suffix(1)), let size = AnnotationSize(rawValue: n)
    {
      c.setSize(size)
      return
    }
    do {
      switch name {
      case "Save Project…": e.save()
      case "Save Project As…": e.save(as: true)
      case "Export…": e.export()
      case "Print…":
        let view = NSImageView(image: NSImage(cgImage: try c.art.rendered(), size: c.art.pointSize))
        view.frame = CGRect(origin: .zero, size: c.art.pointSize)
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        NSPrintOperation(view: view, printInfo: info).run()
      case "Copy Image": c.copyMarks(true)
      case "Clear All Annotations":
        c.selectAll(nil)
        c.deleteSelection()
      case "Zoom In": c.zoom(c.zoomFactor * 1.25)
      case "Zoom Out": c.zoom(c.zoomFactor / 1.25)
      case "Actual Size": c.zoom(1)
      case "Fit in Window": c.zoom(nil)
      default: try transform(name, on: c)
      }
    } catch { e.report(error) }
  }
  private func transform(_ name: String, on c: Canvas) throws {
    let size = c.art.size
    let w = size.width
    let h = size.height
    let next: Artwork
    switch name {
    case "Flip":
      next = try c.art.transformed(
        to: size, by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0))
    case "Rotate Clockwise", "Rotate Counterclockwise":
      let t =
        name == "Rotate Clockwise"
        ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)
        : CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
      next = try c.art.transformed(to: CGSize(width: h, height: w), by: t)
    case "Resize…":
      c.beginCrop(.resize)
      return
    default:
      guard name.hasPrefix("Expand") else { return }
      var r = c.art.rect
      if name == "Expand Top" { r.origin.y -= 100 }
      if name == "Expand Left" { r.origin.x -= 100 }
      if name == "Expand Top" || name == "Expand Bottom" {
        r.size.height += 100
      } else {
        r.size.width += 100
      }
      next = try c.art.framed(r)
    }
    c.replace(next, name)
    c.zoom(nil)
  }
  private func settings() {
    let defaults = UserDefaults.standard
    let alert = NSAlert()
    alert.messageText = "MarkupMatic Settings"
    let options = [
      ("reverse", "Place arrowheads at the beginning"),
      ("disableTyping", "Disable type-to-create labels"),
      ("fixedCanvas", "Keep canvas size fixed when drawing"),
      ("menuBar", "Show capture menu while running"),
    ]
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    let checks = options.map { key, title in
      let b = NSButton(checkboxWithTitle: title, target: nil, action: nil)
      b.state = defaults.bool(forKey: key) ? .on : .off
      stack.addArrangedSubview(b)
      return b
    }
    let field = NSTextField(string: String(defaults.integer(forKey: "delay")))
    stack.addArrangedSubview(
      NSStackView(views: [NSTextField(labelWithString: "Capture delay (1–30 seconds)"), field]))
    let applyUpdates = updates.addSettings(to: stack)
    stack.frame.size = stack.fittingSize
    alert.accessoryView = stack
    alert.addButton(withTitle: "Done")
    alert.addButton(withTitle: "Cancel")
    if alert.runModal() == .alertFirstButtonReturn {
      for (i, o) in options.enumerated() { defaults.set(checks[i].state == .on, forKey: o.0) }
      defaults.set(min(30, max(1, field.integerValue)), forKey: "delay")
      applyUpdates()
      updateStatusItem()
    }
  }
}
