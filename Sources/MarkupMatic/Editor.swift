import AppKit
import UniformTypeIdentifiers

final class ActionButton: NSButton {
  var run: (NSButton) -> Void = { _ in }
  init(
    _ label: String, _ symbol: String? = nil, showTitle: Bool = false,
    run: @escaping (NSButton) -> Void
  ) {
    super.init(frame: .zero)
    self.run = run
    target = self
    action = #selector(performClickAction)
    title = label
    toolTip = label
    setAccessibilityLabel(label)
    if let symbol, let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
      image = icon
      imagePosition = showTitle ? .imageLeading : .imageOnly
    }
    bezelStyle = .rounded
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func performClickAction() { run(self) }
}

final class PanelView: NSView {
  var onLayout: (() -> Void)?
  override var isFlipped: Bool { true }
  override func layout() {
    super.layout()
    onLayout?()
  }
}

final class FileDrag: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
  weak var editor: Editor?
  struct Snapshot {
    let name: String
    let bytes: Data
  }
  override func draw(_ dirtyRect: NSRect) {
    let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 12, yRadius: 12)
    NSColor.controlBackgroundColor.setFill()
    pill.fill()
    NSColor.separatorColor.setStroke()
    pill.stroke()
    let label = "⠿   Drag Me    " + (editor?.format.rawValue.uppercased() ?? "PNG")
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
      .foregroundColor: NSColor.labelColor,
    ]
    let sz = (label as NSString).size(withAttributes: attrs)
    (label as NSString).draw(
      at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2),
      withAttributes: attrs)
  }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func mouseDown(with event: NSEvent) {}
  override func mouseDragged(with event: NSEvent) {
    guard let editor else { return }
    editor.canvas.finishText()
    do {
      let fmt = editor.format
      let img = try editor.canvas.art.rendered(opaque: fmt.lossy || fmt == .bmp)
      let provider = NSFilePromiseProvider(fileType: fmt.type.identifier, delegate: self)
      provider.userInfo = Snapshot(
        name: editor.fileName + "." + fmt.rawValue,
        bytes: try fmt.encode(img, quality: editor.quality))
      let item = NSDraggingItem(pasteboardWriter: provider)
      let ratio = min(130 / CGFloat(img.width), 100 / CGFloat(img.height))
      let size = CGSize(width: CGFloat(img.width) * ratio, height: CGFloat(img.height) * ratio)
      let point = convert(event.locationInWindow, from: nil)
      item.setDraggingFrame(
        CGRect(
          x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width,
          height: size.height),
        contents: NSImage(cgImage: img, size: size))
      beginDraggingSession(with: [item], event: event, source: self)
    } catch { editor.report(error) }
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { .copy }
  func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String)
    -> String
  {
    (provider.userInfo as? Snapshot)?.name ?? "Image.png"
  }
  func filePromiseProvider(
    _ provider: NSFilePromiseProvider, writePromiseTo url: URL,
    completionHandler: @escaping (Error?) -> Void
  ) {
    do {
      guard let payload = provider.userInfo as? Snapshot else { throw ImageError.render }
      try payload.bytes.write(to: url, options: .withoutOverwriting)
      completionHandler(nil)
    } catch { completionHandler(error) }
  }
}

final class Editor: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
  unowned let app: App
  let canvas = Canvas()
  let scroll = NSScrollView()
  private let root = PanelView()
  private let name = NSTextField(string: "Untitled")
  private let zoom = NSPopUpButton()
  private let types = NSPopUpButton()
  private let status = NSTextField(labelWithString: "")
  private let drag = FileDrag()
  let cropControls = CropControls(frame: .zero)
  let rail = AnnotationRail(frame: .zero)
  private(set) var projectURL: URL?
  private var projectDate: Date?
  private func modified(_ url: URL) -> Date? {
    let values = try? FileManager.default.attributesOfItem(atPath: url.path)
    return values?[.modificationDate] as? Date
  }
  private let formats = Format.available
  var quality: CGFloat = 0.85
  var format: Format {
    formats.indices.contains(types.indexOfSelectedItem) ? formats[types.indexOfSelectedItem] : .png
  }
  var fileName: String {
    let text = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    return text.isEmpty ? "Untitled" : text
  }

  init(app: App) {
    self.app = app
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 990, height: 710),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    super.init(window: w)
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.contentMinSize = CGSize(width: 710, height: 520)
    w.contentView = root
    w.center()
    w.setFrame(w.constrainFrameRect(w.frame, to: w.screen), display: false)
    canvas.editor = self
    drag.editor = self
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.drawsBackground = false
    scroll.documentView = canvas
    canvas.registerForDraggedTypes([.fileURL, .png, .tiff, Clipboard.objects])
    build()
    load(Artwork(), title: "Untitled", dirty: false)
  }
  required init?(coder: NSCoder) { fatalError() }
  func load(_ art: Artwork, title: String, dirty: Bool, project: URL? = nil) {
    projectURL = project
    projectDate = project.flatMap(modified)
    name.stringValue = title
    canvas.load(art, dirty: dirty)
    window?.makeFirstResponder(canvas)
  }
  private func build() {
    let snap = ActionButton("Screen Snap", "viewfinder", showTitle: true) { [weak self] _ in
      self?.app.capture.start(.region)
    }
    snap.bezelColor = NSColor(rgb: 0xe34c36)
    let more = ActionButton("Capture options", "chevron.down") { [weak self] button in
      self?.app.captureMenu.popUp(
        positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }
    let open = ActionButton("Open Image", "folder") { [weak self] _ in self?.app.pickFile() }
    let paste = ActionButton("Paste", "clipboard") { [weak self] _ in self?.canvas.accept(.general)
    }
    let copy = ActionButton("Copy Image", "doc.on.doc") { [weak self] _ in
      self?.canvas.copyMarks(true)
    }
    let share = ActionButton("Share", "square.and.arrow.up") { [weak self] button in
      guard let self else { return }
      canvas.finishText()
      do {
        let image = NSImage(cgImage: try canvas.art.rendered(), size: canvas.art.size)
        NSSharingServicePicker(items: [image]).show(
          relativeTo: button.bounds, of: button, preferredEdge: .minY)
      } catch { report(error) }
    }
    let discard = ActionButton("Discard", "trash") { [weak self] _ in
      guard let self, canClose() else { return }
      load(Artwork(), title: "Untitled", dirty: false)
    }
    cropControls.canvas = canvas
    rail.editor = self
    root.addSubview(rail)
    zoom.addItems(withTitles: ["Fit", "25%", "50%", "100%", "200%", "400%", "Custom"])
    zoom.font = .systemFont(ofSize: 11)
    zoom.target = self
    zoom.action = #selector(pickZoom)
    types.addItems(withTitles: formats.map { "." + $0.rawValue })
    types.target = self
    types.action = #selector(pickType)
    drag.toolTip = "Drag the current image to Finder or another app"
    name.delegate = self
    name.isBordered = false
    name.drawsBackground = false
    name.lineBreakMode = .byTruncatingMiddle
    name.font = .systemFont(ofSize: 12, weight: .medium)
    status.alignment = .right
    status.textColor = .secondaryLabelColor
    status.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    for v: NSView in [
      scroll, snap, more, open, paste, copy, share, discard, zoom, name, types, drag, status,
      cropControls, cropControls.footer,
    ] { root.addSubview(v) }
    root.onLayout = { [weak self] in
      guard let self else { return }
      let w = root.bounds.width
      let h = root.bounds.height
      func place(_ v: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat = 30)
      {
        v.frame = CGRect(x: floor(x), y: floor(y), width: floor(width), height: floor(height))
      }
      place(open, 10, 7, 40)
      place(paste, 52, 7, 40)
      place(snap, w / 2 - 90, 7, 141)
      place(more, w / 2 + 51, 7, 39)
      place(copy, w - 136, 7, 40)
      place(share, w - 94, 7, 40)
      place(discard, w - 52, 7, 40)
      let header: CGFloat = cropControls.isHidden ? 0 : 54
      let footer: CGFloat = cropControls.footer.isHidden ? 0 : 44
      place(cropControls, 57, 44, w - 57, header)
      place(cropControls.footer, 57, h - 44 - footer, w - 57, footer)
      place(scroll, 57, 44 + header, w - 57, h - 88 - header - footer)
      place(rail, 0, 44, 57, h - 88)
      let left = min(330, w / 2 - 85)
      place(zoom, 6, h - 36, 104)
      place(name, 114, h - 30, left - 189, 19)
      place(types, left - 75, h - 36, 75)
      place(drag, w / 2 - 73, h - 39, 146, 34)
      place(status, w - 244, h - 30, 226, 19)
      canvas.reflow()
    }
  }
  func refresh() {
    let title = fileName + " — MarkupMatic"
    if window?.title != title { window?.title = title }
    window?.isDocumentEdited = canvas.dirty
    let size = canvas.art.size
    let info = "\(Int(size.width)) × \(Int(size.height))"
    if status.stringValue != info { status.stringValue = info }
    cropControls.update(canvas.cropSession)
    zoom.isEnabled = canvas.cropSession == nil
    name.isEnabled = canvas.cropSession == nil
    let factor = "\(Int((canvas.scale*100).rounded()))%"
    let fitLabel = canvas.fitting ? "Fit " + factor : "Fit"
    if zoom.item(at: 0)?.title != fitLabel { zoom.item(at: 0)?.title = fitLabel }
    let preset = [25, 50, 100, 200, 400].firstIndex(of: Int((canvas.scale * 100).rounded()))
    let index = canvas.fitting ? 0 : preset.map { $0 + 1 } ?? 6
    zoom.item(at: 6)?.isHidden = index != 6
    if index == 6 { zoom.item(at: 6)?.title = factor }
    if zoom.indexOfSelectedItem != index { zoom.selectItem(at: index) }
    rail.update(canvas)
    drag.needsDisplay = true
  }
  func controlTextDidEndEditing(_ obj: Notification) { refresh() }
  @objc func pickZoom() {
    let i = zoom.indexOfSelectedItem
    guard i < 6 else { return }
    canvas.zoom(i > 0 ? [0.25, 0.5, 1, 2, 4][i - 1] : nil)
  }
  @objc func pickType() { drag.needsDisplay = true }

  func select(_ t: Tool) {
    rail.dismiss(force: true)
    canvas.choose(t)
  }
  func customColor() {
    let panel = NSColorPanel.shared
    panel.color = NSColor(rgb: canvas.focusedMark?.rgb ?? canvas.rgb)
    panel.setTarget(app)
    panel.setAction(#selector(App.customColor(_:)))
    panel.orderFront(nil)
  }
  func setColor(_ rgb: Int) {
    canvas.rgb = rgb
    canvas.restyleLabel(color: rgb)
    canvas.change("Color") { doc in for i in canvas.selected { doc.marks[i].rgb = rgb } }
  }
  func setSize(_ i: Int) {
    let size = AnnotationRail.sizes[i]
    canvas.width = size
    canvas.restyleLabel(size: size)
    canvas.change("Size", expanding: canvas.selected) { doc in
      for i in canvas.selected { doc.marks[i].width = size }
    }
  }

  func report(_ error: Error) { NSAlert(error: error).runModal() }
  func export() {
    canvas.finishText()
    let panel = NSSavePanel()
    panel.title = "Export Image"
    panel.allowedContentTypes = [format.type]
    panel.nameFieldStringValue = fileName + "." + format.rawValue
    let slider = NSSlider(
      value: Double(quality), minValue: 0.1, maxValue: 1, target: nil, action: nil)
    slider.frame = CGRect(x: 90, y: 6, width: 180, height: 24)
    if format.lossy {
      let accessory = NSView(frame: CGRect(x: 0, y: 0, width: 280, height: 36))
      let label = NSTextField(labelWithString: "Quality")
      label.frame.origin = CGPoint(x: 14, y: 9)
      accessory.addSubview(label)
      accessory.addSubview(slider)
      panel.accessoryView = accessory
    }
    guard panel.runModal() == .OK, let url = panel.url else { return }
    quality = CGFloat(slider.doubleValue)
    do { try canvas.art.export(format, quality: quality).write(to: url, options: .atomic) } catch {
      report(error)
    }
  }
  @discardableResult func save(as copy: Bool = false) -> Bool {
    canvas.finishText()
    canvas.cancelGesture()
    var url = projectURL
    if !copy, let current = url, modified(current) != projectDate {
      let alert = NSAlert()
      alert.messageText = "This project has changed on disk."
      alert.informativeText = "Save a new copy to preserve the other changes."
      alert.addButton(withTitle: "Save As…")
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else { return false }
      url = nil
    }
    if url == nil || copy {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [UTType(filenameExtension: "markupmatic") ?? .data]
      panel.nameFieldStringValue = fileName + ".markupmatic"
      panel.message =
        "Editable projects contain the original image. Export a flattened image for sharing."
      guard panel.runModal() == .OK else { return false }
      url = panel.url
    }
    guard let url else { return false }
    if let existing = app.owner(of: url), existing !== self {
      let alert = NSAlert()
      alert.messageText = "This project is open in another window. Choose a different file."
      alert.runModal()
      return false
    }
    do {
      try canvas.art.project().write(to: url, options: .atomic)
      projectURL = url
      projectDate = modified(url)
      name.stringValue = url.deletingPathExtension().lastPathComponent
      canvas.markSaved()
      return true
    } catch {
      report(error)
      return false
    }
  }
  func canClose() -> Bool {
    canvas.cancelGesture()
    canvas.finishText()
    guard canvas.dirty else { return true }
    let alert = NSAlert()
    alert.messageText = "Save changes to “" + fileName + "”?"
    alert.informativeText = "Save an editable project to keep the source image and annotations."
    for s in ["Save", "Cancel", "Discard"] { alert.addButton(withTitle: s) }
    switch alert.runModal() {
    case .alertFirstButtonReturn: return save()
    case .alertThirdButtonReturn: return true
    default: return false
    }
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool { canClose() }
  func windowWillClose(_ notification: Notification) {
    app.editors.removeAll { $0 === self }
  }
}
