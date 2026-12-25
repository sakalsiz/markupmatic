import AppKit

final class Canvas: NSView {
  weak var editor: Editor?
  override var isFlipped: Bool { true }
  // AppKit normally changes first responder before mouseDown. Keep the label alive
  // until the canvas can distinguish a wrap handle from a click that ends editing.
  override var acceptsFirstResponder: Bool { editing == nil }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  var art = Artwork()
  var selected = IndexSet() {
    didSet {
      needsDisplay = true
      window?.invalidateCursorRects(for: self)
      editor?.refresh()
    }
  }
  var tool = Tool.arrow
  var stamp = Stamp.rejected
  var rgb = 0xff321e
  var sizes = SizePreferences(defaults: .standard)
  var activeSize: AnnotationSize {
    guard let mark = focusedMark else { return sizes[tool] }
    return .nearest(to: mark, pixelScale: art.pixelScale)
  }
  // scale maps pixels to view points. Zoom is relative to the image's native density.
  private(set) var scale: CGFloat = 1
  var fitting = true
  var zoomFactor: CGFloat { scale * art.pixelScale }
  private var previewSize: CGSize {
    if let cropSession, cropSession.mode == .resize { return cropSession.target }
    return art.size
  }
  private var imageFrame: CGRect {
    CGRect(
      origin: offset,
      size: CGSize(width: previewSize.width * scale, height: previewSize.height * scale))
  }
  private var cropOverlay: CropOverlay? {
    guard let crop = cropSession, crop.mode == .crop else { return nil }
    return CropOverlay(
      image: imageFrame,
      frame: crop.rect.applying(
        CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset.x, ty: offset.y)))
  }
  var offset: CGPoint {
    CGPoint(
      x: floor((bounds.width - previewSize.width * scale) / 2),
      y: floor((bounds.height - previewSize.height * scale) / 2))
  }
  private(set) var editing: InlineLabel?
  var focusedMark: Mark? {
    if let editing { return editing.mark }
    guard selected.count == 1, let i = selected.first, art.marks.indices.contains(i) else {
      return nil
    }
    return art.marks[i]
  }
  private var labelControls: LabelControls? {
    guard let mark = focusedMark, mark.tool == .text else { return nil }
    let content =
      editing?.frame
      ?? mark.textBounds.applying(
        CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset.x, ty: offset.y))
    return LabelControls(content: content, visible: visibleRect, editing: editing != nil)
  }
  private var labelAnchor: LabelAnchor?
  private var dragStart = CGPoint.zero
  private var original: Artwork?
  private enum Gesture {
    case move, draw
    case handle(Int, Int)
    case label(Int?, Mark, LabelControls.Handle)
    case marquee
    case crop(CropSession, CropSession.Drag)
  }
  private var gesture: Gesture?
  var draggingMark: Bool { gesture != nil }

  func cancelGesture() {
    guard gesture != nil else { return }
    if let original { art = original }
    if case .crop(let start, _) = gesture { cropSession = start }
    if case .label(nil, let mark, _) = gesture { editing?.restyle(mark) }
    gesture = nil
    original = nil
    duplicateOrigins = nil
    marquee = nil
    selected = []
    editor?.refresh()
  }
  private var marquee: CGRect?
  private(set) var cropSession: CropSession?
  private var beforeCrop:
    (tool: Tool, scale: CGFloat, fit: Bool, scroll: CGPoint, selection: IndexSet)?
  private var coalescing: (name: String, indices: IndexSet, time: TimeInterval)?
  private var revision = UUID()
  private var saved = UUID()
  var dirty: Bool { revision != saved }
  var pristine: Bool {
    !dirty && art.base == nil && art.marks.isEmpty && editing == nil && cropSession == nil
      && !draggingMark
      && editor?.projectURL == nil
  }
  func markSaved() {
    coalescing = nil
    saved = revision
    editor?.refresh()
  }
  private let history: UndoManager = {
    let manager = UndoManager()
    // Ending a label and applying an image command can share a keyboard event.
    // Give each completed edit its own undo step.
    manager.groupsByEvent = false
    return manager
  }()
  var edits: UndoManager { history }

  func load(_ image: Artwork, dirty: Bool) {
    cancelGesture()
    finishText()
    coalescing = nil
    history.removeAllActions()
    history.levelsOfUndo = 60
    art = image
    selected = []
    labelAnchor = nil
    endCrop()
    revision = UUID()
    if !dirty { saved = revision }
    zoom(nil)
  }

  private func restore(_ state: Artwork, id: UUID, action: String) {
    cancelGesture()
    remember(art, action)
    revision = id
    art = state
    selected = []
    endCrop()
    labelAnchor = nil
    reflow()
  }
  private func remember(_ state: Artwork, _ action: String) {
    coalescing = nil
    let previous = revision
    let group = !history.isUndoing && !history.isRedoing
    if group { history.beginUndoGrouping() }
    history.registerUndo(withTarget: self) { target in
      target.restore(state, id: previous, action: action)
    }
    history.setActionName(action)
    if group { history.endUndoGrouping() }
    revision = UUID()
  }
  func replace(_ next: Artwork, _ name: String) {
    cancelGesture()
    remember(art, name)
    art = next
    selected = []
    labelAnchor = nil
    endCrop()
    reflow()
  }
  func change(_ name: String, expanding indices: IndexSet = [], _ edit: (inout Artwork) -> Void) {
    cancelGesture()
    let before = art
    edit(&art)
    if before.marks != art.marks {
      if !indices.isEmpty { autoExpand(around: indices) }
      let now = ProcessInfo.processInfo.systemUptime
      let merge = name == "Nudge" || name == "Color"
      if !merge || coalescing?.name != name || coalescing?.indices != selected
        || now - (coalescing?.time ?? 0) > 0.45
      {
        remember(before, name)
      }
      if merge { coalescing = (name, selected, now) }
    }
    needsDisplay = true
    editor?.refresh()
  }
  func setSize(_ size: AnnotationSize) {
    let tools =
      selected.isEmpty ? [editing?.mark.tool ?? tool] : selected.map { art.marks[$0].tool }
    for target in Set(tools) { sizes[target] = size }
    if let editing {
      restyleLabel(size: size.width(for: editing.mark.tool, pixelScale: art.pixelScale))
    }
    change("Size", expanding: selected) { doc in
      for i in selected { size.apply(to: &doc.marks[i], pixelScale: doc.pixelScale) }
    }
  }

  func newMark(_ tool: Tool, at point: CGPoint) -> Mark {
    var mark = Mark(tool: tool, a: point, b: point, rgb: rgb)
    sizes[tool].apply(to: &mark, pixelScale: art.pixelScale)
    mark.stamp = stamp
    if tool == .text {
      mark.outlined = true
      mark.textFace = .helveticaBold
    }
    return mark
  }

  func choose(_ t: Tool) {
    if t == .crop {
      beginCrop(.crop)
      return
    }
    if cropSession != nil { cancelCrop() }
    cancelGesture()
    finishText()
    selected = []
    labelAnchor = nil
    tool = t
    window?.invalidateCursorRects(for: self)
    window?.makeFirstResponder(self)
    editor?.refresh()
  }
  func reflow() {
    guard let scroll = enclosingScrollView else {
      needsDisplay = true
      editor?.refresh()
      return
    }
    let available = scroll.contentSize
    if fitting {
      let image = CGSize(
        width: max(art.size.width, previewSize.width) / art.pixelScale,
        height: max(art.size.height, previewSize.height) / art.pixelScale)
      scale = max(0.01, EditorLayout.fitScale(for: image, in: available) / art.pixelScale)
    }
    setFrameSize(
      CGSize(
        width: max(available.width, ceil(previewSize.width * scale) + 60),
        height: max(available.height, ceil(previewSize.height * scale) + 60)))
    editing?.position()
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
    editor?.refresh()
  }
  func zoom(_ value: CGFloat?, around cursor: CGPoint? = nil) {
    cancelGesture()
    finishText()
    let clip = enclosingScrollView?.contentView
    let anchor = cursor ?? clip?.bounds.center ?? bounds.center
    let pixel = (anchor - offset) * (1 / scale)
    let relative = anchor - (clip?.bounds.origin ?? .zero)
    fitting = value == nil
    scale = max(0.01, min(value ?? 1, 8)) / art.pixelScale
    reflow()
    if let clip {
      let desired =
        fitting
        ? bounds.center - CGPoint(x: clip.bounds.width / 2, y: clip.bounds.height / 2)
        : offset + pixel * scale - relative
      clip.scroll(
        to: clip.constrainBoundsRect(CGRect(origin: desired, size: clip.bounds.size)).origin)
      enclosingScrollView?.reflectScrolledClipView(clip)
    }
  }
  override func magnify(with event: NSEvent) {
    guard cropSession == nil else { return }
    zoom(zoomFactor * (1 + event.magnification), around: convert(event.locationInWindow, from: nil))
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor(rgb: 0x202023).setFill()
    dirtyRect.fill()
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.saveGState()
    c.translateBy(x: offset.x, y: offset.y)
    c.scaleBy(
      x: scale * previewSize.width / art.size.width, y: scale * previewSize.height / art.size.height
    )
    c.saveGState()
    c.clip(to: art.rect)
    if art.base?.alphaInfo != nil {
      NSColor(white: 0.94, alpha: 1).setFill()
      art.rect.fill()
      NSColor(white: 0.82, alpha: 1).setFill()
      let tile = 9 / scale
      let visible = c.boundingBoxOfClipPath.intersection(art.rect)
      if !visible.isEmpty {
        for y in Int(visible.minY / tile)...Int(visible.maxY / tile) {
          for x in Int(visible.minX / tile)...Int(visible.maxX / tile) where (x + y) % 2 == 0 {
            c.fill(CGRect(x: CGFloat(x) * tile, y: CGFloat(y) * tile, width: tile, height: tile))
          }
        }
      }
    }
    art.paint(c, skipping: editing?.index, displayScale: scale * previewSize.width / art.size.width)
    if let editing, editing.mark.tool == .stamp {
      editing.draft.paint(displayScale: scale, editingCaption: true)
    }
    c.restoreGState()
    func outline(_ path: NSBezierPath) {
      NSColor.systemCyan.setStroke()
      path.lineWidth = 1.8 / scale
      path.stroke()
    }
    func dot(_ p: CGPoint, _ title: String = "") {
      let radius: CGFloat = (title.isEmpty ? 5 : 10) / scale
      let circle = NSBezierPath(ovalIn: CGRect(origin: p, size: .zero).padded(radius))
      NSColor.systemBlue.setFill()
      circle.fill()
      NSColor.white.setStroke()
      circle.lineWidth = 1.5 / scale
      circle.stroke()
      if !title.isEmpty {
        (title as NSString).draw(
          at: p - CGPoint(x: 4 / scale, y: 8 / scale),
          withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 13 / scale), .foregroundColor: NSColor.white,
          ])
      }
    }
    for index in selected where art.marks.indices.contains(index) {
      let m = art.marks[index]
      if m.tool == .text && selected.count == 1 { continue }
      if m.tool == .stamp && selected.count == 1 {
        let radius = m.stampHandleRadius(at: scale)
        outline(NSBezierPath(ovalIn: CGRect(origin: m.a, size: .zero).padded(radius)))
      } else {
        outline(m.tool == .arrow ? m.path : NSBezierPath(rect: m.bounds))
      }
      if selected.count == 1 {
        for (n, p) in m.handles(at: scale).enumerated() {
          dot(p, m.tool == .stamp ? (n == 0 ? "+" : "a") : "")
        }
      }
    }
    if let marquee { outline(NSBezierPath(rect: marquee)) }
    c.restoreGState()
    if let mark = focusedMark { labelControls?.draw(for: mark) }
    if let editing, editing.mark.tool == .text, editing.mark.outlined {
      // TextKit handles the caret, selection and live ink. Paint its backing
      // here so the outline can extend past the text field's bounds.
      c.saveGState()
      c.translateBy(x: offset.x, y: offset.y)
      c.scaleBy(x: scale, y: scale)
      editing.draft.paintText(scale: zoomFactor, outlineOnly: true)
      c.restoreGState()
    }
    cropOverlay?.draw()
  }

  override func resetCursorRects() {
    if let cropOverlay {
      cropOverlay.installCursors(on: self)
      return
    }
    if tool == .text {
      addCursorRect(imageFrame.intersection(visibleRect), cursor: .iBeam)
    }
    if let controls = labelControls {
      if !controls.editing {
        addCursorRect(controls.rect, cursor: .openHand)
        addCursorRect(
          CGRect(origin: controls.outlineCenter, size: .zero).padded(14), cursor: .pointingHand)
        addCursorRect(
          CGRect(origin: controls.point(.scale), size: .zero).padded(8),
          cursor: CropSession.Grip.bottomRight.cursor)
      }
      for handle: LabelControls.Handle in [.left, .right] {
        addCursorRect(
          CGRect(origin: controls.point(handle), size: .zero).padded(9), cursor: .resizeLeftRight)
      }
    }
  }

  private func location(_ e: NSEvent) -> CGPoint {
    (convert(e.locationInWindow, from: nil) - offset) * (1 / scale)
  }
  override func mouseDown(with event: NSEvent) {
    cancelGesture()
    editor?.rail.dismiss()
    let click = convert(event.locationInWindow, from: nil)
    if let handle = labelControls?.hit(at: click), let mark = editing?.draft ?? focusedMark {
      if let editing { window?.makeFirstResponder(editing.field) }
      if handle == .outline {
        toggleOutline()
      } else {
        dragStart = location(event)
        original = art
        editing?.detachAnchor()
        gesture = .label(editing == nil ? selected.first : nil, mark, handle)
      }
      return
    }
    let editedTool = editing?.mark.tool
    finishText()
    window?.makeFirstResponder(self)
    // Clicking away from a stamp caption ends the edit and consumes this click.
    if editedTool == .stamp { return }
    let p = location(event)
    dragStart = p
    original = art
    labelAnchor = nil
    if let session = cropSession {
      guard
        let drag = session.drag(
          at: p, tolerance: 11 / scale, drawNew: event.modifierFlags.contains(.option))
      else { return }
      if event.clickCount == 2 && session.rect.contains(p) {
        applyCrop()
        return
      }
      gesture = .crop(session, drag)
      return
    }
    if selected.count == 1, let i = selected.first {
      let m = art.marks[i]
      let handles = m.handles(at: scale)
      let radius =
        m.tool == .stamp
        ? 11 / scale : min(8 / scale, max(2, min(m.bounds.width, m.bounds.height) * 0.35))
      if let h = handles.firstIndex(where: { ($0 - p).length < radius }) {
        if m.tool == .stamp && h == 1 {
          beginText(m, index: i)
          return
        }
        gesture = .handle(i, h)
        return
      }
    }
    let hit =
      art.marks.indices.reversed().first { art.marks[$0].hits(p, tolerance: 4 / scale) }
      ?? (labelControls?.rect.contains(click) == true ? selected.first : nil)
    if let i = hit, !event.modifierFlags.contains(.control) {
      let m = art.marks[i]
      if event.clickCount == 2 && [.text, .stamp].contains(m.tool) {
        beginText(m, index: i, at: click)
        return
      }
      if event.modifierFlags.contains(.shift) {
        if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
        return
      }
      if !selected.contains(i) { selected = IndexSet(integer: i) }
      if event.modifierFlags.contains(.option) {
        let duplicates = selected.map { art.marks[$0] }
        let first = art.marks.count
        duplicateOrigins = duplicates
        art.marks += duplicates
        selected = IndexSet(integersIn: first..<art.marks.count)
      }
      gesture = .move
      return
    }
    selected = []
    if event.modifierFlags.contains(.command) {
      gesture = .marquee
      return
    }
    guard editedTool == nil, art.rect.contains(p) else { return }
    var m = newMark(tool, at: p)
    if tool == .text {
      let start = CGPoint(
        x: min(p.x + 2 / scale, max(0, art.size.width - m.font.pointSize * 1.5)),
        y: max(0, p.y - m.font.pointSize * 0.6))
      m.a = start
      m.b = start
      beginText(m)
      return
    }
    if tool == .mosaic && art.base == nil { return }
    guard art.marks.count < 10_000 else {
      NSSound.beep()
      return
    }
    art.marks.append(m)
    gesture = .draw
    needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    guard let gesture, let old = original else { return }
    let p = location(event)
    let delta = p - dragStart
    switch gesture {
    case .marquee:
      marquee = CGRect(from: dragStart, to: p)
      selected = IndexSet(art.marks.indices.filter { marquee!.intersects(art.marks[$0].bounds) })
    case .crop(let start, let drag):
      updateCrop(start.dragging(drag, from: dragStart, to: p, viewScale: scale))
    case .move:
      for (n, i) in selected.enumerated() {
        if let duplicates = duplicateOrigins {
          art.marks[i] = duplicates[n].moved(delta)
        } else {
          art.marks[i] = old.marks[i].moved(delta)
        }
      }
    case .label(let index, let mark, let handle):
      let resized = mark.adjustingText(handle, by: delta)
      if let index { art.marks[index] = resized } else { editing?.restyle(resized) }
    case .handle(let i, let h):
      let m = old.marks[i]
      switch m.tool {
      case .stamp:
        let direction = p - m.a
        art.marks[i].tail = direction.length < 0.001 ? nil : direction.unit
      case .arrow, .line:
        if h == 0 { art.marks[i].a = p } else { art.marks[i].b = p }
      default:
        art.marks[i].a = m.handles(at: scale)[(h + 2) % 4]
        art.marks[i].b = p
      }
    case .draw:
      let i = art.marks.count - 1
      var end = p
      if event.modifierFlags.contains(.shift) {
        if tool.isBox {
          let side = max(abs(delta.x), abs(delta.y))
          end = dragStart + CGPoint(x: delta.x < 0 ? -side : side, y: delta.y < 0 ? -side : side)
        } else if tool == .arrow || tool == .line {
          let angle = (atan2(delta.y, delta.x) / (.pi / 4)).rounded() * (CGFloat.pi / 4)
          end = dragStart + CGPoint(x: cos(angle), y: sin(angle)) * delta.length
        }
      }
      if tool.isInk { art.marks[i].points.append(p) }
      if tool == .stamp { art.marks[i].a = p }
      art.marks[i].b = end
      if tool == .arrow && UserDefaults.standard.bool(forKey: "reverse") {
        art.marks[i].a = end
        art.marks[i].b = dragStart
      }
    }
    needsDisplay = true
  }
  private var duplicateOrigins: [Mark]?
  override func mouseUp(with event: NSEvent) {
    defer {
      original = nil
      gesture = nil
      marquee = nil
      duplicateOrigins = nil
      window?.invalidateCursorRects(for: self)
      needsDisplay = true
    }
    guard let gesture, let before = original else { return }
    var name = "Edit"
    switch gesture {
    case .marquee, .crop:
      editor?.refresh()
      return
    case .draw:
      let m = art.marks.last!
      if m.tool != .stamp && (m.a - m.b).length < 1 && m.points.isEmpty {
        art = before
        labelAnchor = LabelAnchor(point: dragStart)
        return
      }
      if m.tool == .arrow { labelAnchor = LabelAnchor(point: m.a, direction: (m.b - m.a).unit) }
      name = m.tool.rawValue
    case .move:
      if duplicateOrigins != nil && (location(event) - dragStart).length * scale < 2 {
        art = before
        selected = []
        return
      }
      name = duplicateOrigins == nil ? "Move" : "Duplicate"
    case .handle, .label: name = "Adjust"
    }
    if before.marks != art.marks {
      let affected = selected.isEmpty ? IndexSet(integer: art.marks.count - 1) : selected
      autoExpand(around: affected)
      remember(before, name)
      editor?.refresh()
    }
  }

  // Keep expansion in the same undo step as the gesture. Ignore old, partially cropped
  // marks so drawing elsewhere cannot unexpectedly bring them back into view.
  private func autoExpand(around indices: IndexSet) {
    guard !UserDefaults.standard.bool(forKey: "fixedCanvas") else { return }
    var area = art.rect
    for index in indices where art.marks.indices.contains(index) {
      let mark = art.marks[index]
      guard mark.tool != .mosaic else { continue }
      let bounds = mark.bounds
      if !area.contains(bounds) { area = area.union(bounds.padded(8)) }
    }
    guard area != art.rect else { return }
    area = area.integral
    guard let expanded = try? art.framed(area), expanded.marks.count == art.marks.count else {
      return
    }
    art = expanded
    if let p = labelAnchor?.point { labelAnchor?.point = p - area.origin }
    reflow()
  }

  func beginCrop(_ mode: CropSession.Mode) {
    cancelGesture()
    finishText()
    window?.makeFirstResponder(self)
    if cropSession?.mode == mode { return }
    if beforeCrop == nil {
      beforeCrop = (
        tool, scale, fitting, enclosingScrollView?.contentView.bounds.origin ?? .zero, selected
      )
    }
    selected = []
    labelAnchor = nil
    tool = .crop
    fitting = true
    cropSession = CropSession(source: art.size, mode: mode)
    editor?.refresh()
    editor?.window?.contentView?.layoutSubtreeIfNeeded()
    reflow()
  }
  func updateCrop(_ state: CropSession) {
    guard state.mode == cropSession?.mode, state.source == art.size else { return }
    cropSession = state
    if state.mode == .resize {
      reflow()
    } else {
      needsDisplay = true
      window?.invalidateCursorRects(for: self)
      editor?.refresh()
    }
  }
  private func endCrop() {
    guard let saved = beforeCrop else { return }
    tool = saved.tool
    cropSession = nil
    beforeCrop = nil
  }
  func cancelCrop() {
    guard let saved = beforeCrop else { return }
    cancelGesture()
    window?.makeFirstResponder(self)
    endCrop()
    scale = saved.scale
    fitting = saved.fit
    selected = saved.selection
    editor?.refresh()
    editor?.window?.contentView?.layoutSubtreeIfNeeded()
    reflow()
    if let scroll = enclosingScrollView {
      let clip = scroll.contentView
      clip.scroll(
        to: clip.constrainBoundsRect(CGRect(origin: saved.scroll, size: clip.bounds.size)).origin)
      scroll.reflectScrolledClipView(clip)
    }
  }
  func applyCrop() {
    guard let session = cropSession, editor?.cropControls.canApply != false else { return }
    guard session.dimensions != art.size else {
      cancelCrop()
      return
    }
    do {
      let result = try session.applied(to: art)
      window?.makeFirstResponder(self)
      replace(result, session.mode == .crop ? "Crop" : "Resize")
      zoom(nil)
    } catch { editor?.report(error) }
  }

  func restyleLabel(color: Int? = nil, size: CGFloat? = nil) {
    guard let editing else { return }
    var mark = editing.mark
    if let color { mark.rgb = color }
    if let size { mark.width = size }
    editing.restyle(mark)
  }
  func toggleOutline() {
    if let editing, editing.mark.tool == .text {
      var mark = editing.mark
      mark.outlined.toggle()
      editing.restyle(mark)
      return
    }
    change("Text Outline") { doc in
      for i in selected where doc.marks[i].tool == .text { doc.marks[i].outlined.toggle() }
    }
  }
  func beginText(_ mark: Mark, index: Int? = nil, at point: CGPoint? = nil, initial: NSEvent? = nil)
  {
    guard index != nil || art.marks.count < 10_000 else {
      NSSound.beep()
      return
    }
    selected = []
    gesture = nil
    original = nil
    let label = InlineLabel(mark, index: index, anchor: initial == nil ? nil : labelAnchor)
    editing = label
    addSubview(label)
    label.position()
    label.focus(at: point, initial: initial)
    editor?.refresh()
  }
  func finishText(restoreFocus: Bool = true) {
    guard let label = editing else { return }
    let focus = window?.firstResponder === label.field
    let mark = label.draft
    editing = nil
    label.field.delegate = nil
    label.removeFromSuperview()
    if focus && restoreFocus { window?.makeFirstResponder(self) }
    window?.invalidateCursorRects(for: self)
    labelAnchor = nil
    // Merely entering and leaving an existing label must not expand a cropped image.
    if let i = label.index, art.marks[i] == mark {
      needsDisplay = true
      editor?.refresh()
      return
    }
    change("Text") { doc in
      if let i = label.index {
        if mark.tool == .text && mark.text.isEmpty {
          doc.marks.remove(at: i)
        } else {
          doc.marks[i] = mark
        }
      } else if !mark.text.isEmpty {
        doc.marks.append(mark)
      }
    }
    if !mark.text.isEmpty {
      autoExpand(around: IndexSet(integer: label.index ?? art.marks.count - 1))
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let editing, window?.firstResponder === editing.field,
      event.modifierFlags.contains(.command),
      event.keyCode == 36 || event.keyCode == 76
    {
      finishText()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func keyDown(with event: NSEvent) {
    if draggingMark && event.keyCode != 53 { return }
    switch event.keyCode {
    case 53:
      if editor?.rail.dismiss(force: true) == true { return }
      if cropSession != nil {
        cancelCrop()
        return
      }
      cancelGesture()
      choose(tool)
    case 36, 76: applyCrop()
    case 51, 117: deleteSelection()
    case 123...126:
      let amount: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
      let delta =
        [CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: -1)][
          Int(event.keyCode) - 123] * amount
      if let session = cropSession {
        if session.mode == .crop { updateCrop(session.dragging(.move, from: .zero, to: delta)) }
        return
      }
      change("Nudge", expanding: selected) { doc in
        for i in selected { doc.marks[i] = doc.marks[i].moved(delta) }
      }
    default:
      guard event.modifierFlags.intersection([.command, .control, .function]).isEmpty,
        let chars = event.characters,
        !chars.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
        !UserDefaults.standard.bool(forKey: "disableTyping"), tool != .crop
      else {
        super.keyDown(with: event)
        return
      }
      let p = labelAnchor?.point ?? art.rect.center
      var label = newMark(.text, at: p)
      let width = label.width
      let start = CGPoint(
        x: max(0, min(p.x - width * 2, art.size.width - width * 5)), y: max(0, p.y - width * 6))
      label.a = start
      label.b = start
      beginText(label, initial: event)
    }
  }
  override func selectAll(_ sender: Any?) {
    guard cropSession == nil else { return }
    cancelGesture()
    selected = IndexSet(art.marks.indices)
  }
  func deleteSelection() {
    cancelGesture()
    guard !selected.isEmpty else { return }
    change("Delete") { doc in for i in selected.reversed() { doc.marks.remove(at: i) } }
    selected = []
  }
  @objc func copy(_ sender: Any?) { copyMarks(false) }
  @objc func cut(_ sender: Any?) {
    if !draggingMark && !selected.isEmpty && copyMarks(false) { deleteSelection() }
  }
  @discardableResult func copyMarks(_ all: Bool, to board: NSPasteboard = .general) -> Bool {
    cancelGesture()
    finishText()
    do {
      try Clipboard.write(art, selection: all ? [] : selected, to: board)
      return true
    } catch {
      editor?.report(error)
      return false
    }
  }
  @objc func paste(_ sender: Any?) { accept(.general) }
  @discardableResult func accept(_ board: NSPasteboard) -> Bool {
    cancelGesture()
    finishText()
    do {
      switch try Clipboard.read(board, targetScale: art.pixelScale) {
      case .files(let urls):
        guard let editor else { return false }
        return editor.app.openFiles(urls, in: editor)
      case .image(let image):
        guard let editor else { return false }
        editor.app.receive(image, title: "Pasted Image", in: editor)
      case .annotations(let marks):
        if cropSession != nil { cancelCrop() }
        guard art.marks.count + marks.count <= 10_000 else { throw ImageError.invalid }
        let extent = marks.reduce(CGRect.null) { $0.union($1.bounds) }
        let offset = 12 * art.pixelScale
        let shifted = extent.offsetBy(dx: offset, dy: offset)
        let delta =
          art.rect.contains(shifted)
          ? CGPoint(x: offset, y: offset)
          : (art.rect.contains(extent) ? .zero : art.rect.center - extent.center)
        let start = art.marks.count
        let added = IndexSet(integersIn: start..<(start + marks.count))
        change("Paste", expanding: added) { $0.marks += marks.map { $0.moved(delta) } }
        selected = added
      }
      return true
    } catch {
      editor?.report(error)
      return false
    }
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    accept(sender.draggingPasteboard)
  }
}
