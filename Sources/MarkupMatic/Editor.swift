import AppKit
import UniformTypeIdentifiers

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
  override var isFlipped: Bool { true }
  struct Snapshot {
    let name: String
    let bytes: Data
  }
  override func draw(_ dirtyRect: NSRect) {
    let ink = EditorChrome.plate(bounds, radius: 16)
    let y = bounds.midY
    NSColor.secondaryLabelColor.setFill()
    for x: CGFloat in [17, 21] {
      for row in -1...1 {
        let dot = CGRect(x: x - 1, y: y + CGFloat(row * 4) - 1, width: 2, height: 2)
        NSBezierPath(ovalIn: dot).fill()
      }
    }
    EditorChrome.label(
      "Drag Me", font: .systemFont(ofSize: 12, weight: .semibold),
      ink: ink, at: CGPoint(x: 58, y: y))
    let tag = CGRect(x: 93, y: y - 10, width: 43, height: 20)
    EditorChrome.accent(NSBezierPath(roundedRect: tag, xRadius: 7, yRadius: 7))
    let format = editor?.format.rawValue.uppercased() ?? "PNG"
    EditorChrome.label(
      format, font: .systemFont(ofSize: 10, weight: .bold), ink: .white,
      at: tag.center)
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
        bytes: try fmt.encode(
          img, quality: editor.quality, pixelScale: editor.canvas.art.pixelScale))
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
  private let zoom = EditorPicker("Zoom", symbol: "magnifyingglass")
  private let types = EditorPicker("Export format")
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

  init(app: App, relativeTo previous: NSWindow? = nil) {
    self.app = app
    let blank = Artwork()
    let w = NSWindow(
      contentRect: NSRect(origin: .zero, size: EditorLayout.contentSize(for: blank.pointSize)),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
      defer: false,
      screen: previous?.screen ?? NSScreen.main
    )
    super.init(window: w)
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.contentMinSize = EditorLayout.minimum
    w.contentView = root
    w.center()
    if let frame = previous?.frame {
      _ = w.cascadeTopLeft(from: CGPoint(x: frame.minX + 22, y: frame.maxY - 22))
    }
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
    load(blank, title: "Untitled", dirty: false)
  }
  required init?(coder: NSCoder) { fatalError() }
  func load(_ art: Artwork, title: String, dirty: Bool, project: URL? = nil) {
    projectURL = project
    projectDate = project.flatMap(modified)
    name.stringValue = title
    if let w = window, let screen = w.screen ?? NSScreen.main,
      !w.styleMask.contains(.fullScreen), (w.tabbedWindows?.count ?? 1) <= 1
    {
      let frame = EditorLayout.frame(
        for: art.pointSize, blank: art.base == nil && project == nil, centeredAt: w.frame.center,
        visibleFrame: screen.visibleFrame,
        titleHeight: w.frame.height - w.contentRect(forFrameRect: w.frame).height)
      if w.frame != frame { w.setFrame(frame, display: false) }
    }
    root.layoutSubtreeIfNeeded()
    canvas.load(art, dirty: dirty)
    window?.makeFirstResponder(canvas)
  }
  private func build() {
    let snap = ActionButton(
      "Screen Snap", "viewfinder", showTitle: true, style: .primary,
      segment: .leading
    ) { [weak self] _ in
      self?.app.capture.start(.region)
    }
    let more = ActionButton("Capture options", "chevron.down", style: .primary, segment: .trailing)
    { [weak self] button in
      self?.app.captureMenu.popUp(
        positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }
    let open = ActionButton("Open Image", "folder", segment: .leading) { [weak self] _ in
      self?.app.pickFile()
    }
    let paste = ActionButton("Paste", "clipboard", segment: .trailing) { [weak self] _ in
      self?.canvas.accept(.general)
    }
    let copy = ActionButton("Copy Image", "doc.on.doc", segment: .leading) { [weak self] _ in
      self?.canvas.copyMarks(true)
    }
    let share = ActionButton("Share", "square.and.arrow.up", segment: .trailing) {
      [weak self] button in
      guard let self else { return }
      canvas.finishText()
      do {
        let image = NSImage(cgImage: try canvas.art.rendered(), size: canvas.art.pointSize)
        NSSharingServicePicker(items: [image]).show(
          relativeTo: button.bounds, of: button, preferredEdge: .minY)
      } catch { report(error) }
    }
    let discard = ActionButton("Discard", "trash", style: .discard) { [weak self] _ in
      guard let self, canClose() else { return }
      load(Artwork(), title: "Untitled", dirty: false)
    }
    cropControls.canvas = canvas
    rail.editor = self
    root.addSubview(rail)
    zoom.addItems(withTitles: ["Fit", "25%", "50%", "100%", "200%", "400%", "Custom"])
    zoom.target = self
    zoom.action = #selector(pickZoom)
    types.addItems(withTitles: formats.map { "." + $0.rawValue })
    types.target = self
    types.action = #selector(pickType)
    drag.toolTip = "Drag the current image to Finder or another app"
    name.delegate = self
    name.setAccessibilityLabel("File name")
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
      let bar = EditorLayout.bar
      let side = EditorLayout.rail
      let y = (bar - 34) / 2
      place(open, 10, y, 41, 34)
      place(paste, 51, y, 41, 34)
      place(snap, w / 2 - 89, y - 1, 140, 36)
      place(more, w / 2 + 51, y - 1, 38, 36)
      place(copy, w - 138, y, 41, 34)
      place(share, w - 97, y, 41, 34)
      place(discard, w - 51, y, 41, 34)
      let header: CGFloat = cropControls.isHidden ? 0 : 54
      let footer: CGFloat = cropControls.footer.isHidden ? 0 : 44
      place(cropControls, side, bar, w - side, header)
      place(cropControls.footer, side, h - bar - footer, w - side, footer)
      place(scroll, side, bar + header, w - side, h - 2 * bar - header - footer)
      place(rail, 0, bar, side, h - 2 * bar)
      let left = min(372, w / 2 - 86)
      let center = h - bar / 2
      place(zoom, 10, center - 16, 104, 32)
      place(name, 120, center - 8, left - 192, 18)
      place(types, left - 68, center - 16, 68, 32)
      place(drag, w / 2 - 73, center - 18, 146, 36)
      place(status, w - 240, center - 7, 224, 18)
      canvas.reflow()
    }
  }
  func refresh() {
    let title = fileName + " — MarkupMatic"
    if window?.title != title { window?.title = title }
    window?.isDocumentEdited = canvas.dirty
    let size = canvas.art.size
    let info =
      "\(Int(size.width)) × \(Int(size.height))" + (canvas.art.pixelScale == 2 ? "  Hi-Res" : "")
    if status.stringValue != info { status.stringValue = info }
    cropControls.update(canvas.cropSession)
    zoom.isEnabled = canvas.cropSession == nil
    name.isEnabled = canvas.cropSession == nil
    let percent = Int((canvas.zoomFactor * 100).rounded())
    let factor = "\(percent)%"
    let fitLabel = canvas.fitting ? "Fit " + factor : "Fit"
    if zoom.item(at: 0)?.title != fitLabel {
      zoom.item(at: 0)?.title = fitLabel
      zoom.needsDisplay = true
    }
    let preset = [25, 50, 100, 200, 400].firstIndex(of: percent)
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
  func windowDidBecomeMain(_ notification: Notification) { rail.update(canvas) }
  func windowWillClose(_ notification: Notification) {
    app.editors.removeAll { $0 === self }
  }
}
