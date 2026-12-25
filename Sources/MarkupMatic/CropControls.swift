import AppKit

private final class CropModes: NSSegmentedControl {
  override var isFlipped: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    let track = NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 10, yRadius: 10)
    NSColor.black.withAlphaComponent(0.28).setFill()
    track.fill()
    NSColor.white.withAlphaComponent(0.10).setStroke()
    track.stroke()
    let width = bounds.width / CGFloat(segmentCount)
    for i in 0..<segmentCount {
      let rect = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: bounds.height)
      let selected = isSelected(forSegment: i)
      if selected { EditorChrome.plate(rect, radius: 8) }
      EditorChrome.iconLabel(
        label(forSegment: i) ?? "", image: image(forSegment: i),
        font: .systemFont(ofSize: 12, weight: .semibold),
        ink: selected ? .white : .secondaryLabelColor, at: rect.center)
    }
  }
}

// Both modes share the same dimension fields. The scale control sits below the image.
final class CropControls: NSView, NSTextFieldDelegate {
  weak var canvas: Canvas?
  override var isFlipped: Bool { true }
  private let modes = CropModes(
    labels: ["Crop", "Resize"], trackingMode: .selectOne, target: nil, action: nil)
  private let widthField = NSTextField()
  private let heightField = NSTextField()
  private let times = NSTextField(labelWithString: "×")
  private let errorLabel = NSTextField(labelWithString: "")
  private lazy var cancel = ActionButton("Cancel", "xmark", showTitle: true) { [weak self] _ in
    self?.canvas?.cancelCrop()
  }
  private lazy var apply = ActionButton("Apply", "checkmark", showTitle: true, style: .primary) {
    [weak self] _ in
    self?.canvas?.applyCrop()
  }

  let footer = PanelView()
  private let slider = NSSlider(value: 1, minValue: 0.1, maxValue: 2, target: nil, action: nil)
  private lazy var minus = ActionButton("Scale down", "minus") { [weak self] _ in self?.step(-1) }
  private lazy var plus = ActionButton("Scale up", "plus") { [weak self] _ in self?.step(1) }
  private lazy var percent = ActionButton("100%") { [weak self] _ in self?.scale(to: 1) }
  private var last: CropSession?
  var canApply: Bool { apply.isEnabled }

  override init(frame: CGRect) {
    super.init(frame: frame)
    for v in [self, footer] {
      v.wantsLayer = true
      v.layer?.backgroundColor = NSColor(rgb: 0x202023).cgColor
      v.appearance = NSAppearance(named: .darkAqua)
      v.isHidden = true
    }
    modes.target = self
    modes.action = #selector(switchCropMode)
    modes.segmentStyle = .rounded
    for (i, icon) in ["crop", "arrow.up.left.and.arrow.down.right"].enumerated() {
      modes.setImage(NSImage(systemSymbolName: icon, accessibilityDescription: nil), forSegment: i)
      modes.setImageScaling(.scaleProportionallyDown, forSegment: i)
      modes.setWidth(76, forSegment: i)
    }
    for (field, label) in [(widthField, "Width in pixels"), (heightField, "Height in pixels")] {
      field.delegate = self
      field.alignment = .center
      field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
      field.bezelStyle = .roundedBezel
      field.usesSingleLineMode = true
      field.setAccessibilityLabel(label)
      field.toolTip = label
    }
    widthField.nextKeyView = heightField
    heightField.nextKeyView = widthField
    times.textColor = .secondaryLabelColor
    times.alignment = .center
    errorLabel.alignment = .center
    errorLabel.textColor = .systemOrange
    errorLabel.font = .systemFont(ofSize: 11)
    for v: NSView in [modes, widthField, times, heightField, cancel, apply, errorLabel] {
      addSubview(v)
    }

    slider.target = self
    slider.action = #selector(slide)
    slider.isContinuous = true
    slider.trackFillColor = NSColor(rgb: 0xed4f3b)
    slider.setAccessibilityLabel("Resize scale")
    percent.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    percent.toolTip = "Reset to original size"
    percent.setAccessibilityLabel("Reset to original size")
    for v: NSView in [minus, slider, plus, percent] { footer.addSubview(v) }
    footer.onLayout = { [weak self] in
      guard let self else { return }
      let x = floor(footer.bounds.midX) - 190
      minus.frame = CGRect(x: x, y: 2, width: 36, height: 30)
      slider.frame = CGRect(x: x + 43, y: 5, width: 216, height: 24)
      plus.frame = CGRect(x: x + 266, y: 2, width: 36, height: 30)
      percent.frame = CGRect(x: x + 311, y: 2, width: 78, height: 30)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layout() {
    super.layout()
    let x = floor(bounds.midX)
    modes.frame = CGRect(x: 17, y: 10, width: 166, height: 30)
    widthField.frame = CGRect(x: x - 86, y: 13, width: 76, height: 23)
    times.frame = CGRect(x: x - 10, y: 16, width: 20, height: 18)
    heightField.frame = CGRect(x: x + 10, y: 13, width: 76, height: 23)
    cancel.frame = CGRect(x: bounds.width - 194, y: 10, width: 94, height: 30)
    apply.frame = CGRect(x: bounds.width - 100, y: 10, width: 88, height: 30)
    errorLabel.frame = CGRect(x: 8, y: 37, width: bounds.width - 16, height: 16)
  }

  func update(_ session: CropSession?) {
    let changedMode = last?.mode != session?.mode
    if changedMode {
      errorLabel.stringValue = ""
      apply.isEnabled = true
      isHidden = session == nil
      footer.isHidden = session?.mode != .resize
      apply.keyEquivalent = session == nil ? "" : "\r"
      cancel.keyEquivalent = session == nil ? "" : "\u{1b}"
      superview?.needsLayout = true
    }
    if let session {
      if changedMode || last?.dimensions != session.dimensions {
        modes.selectedSegment = session.mode.rawValue
        for (field, value) in [
          (widthField, session.dimensions.width), (heightField, session.dimensions.height),
        ] {
          if field.currentEditor() == nil && canApply { field.stringValue = String(Int(value)) }
        }
      }
      if session.mode == .resize {
        slider.doubleValue = Double(session.factor)
        percent.title = "\(Int((session.factor * 100).rounded()))%"
        minus.isEnabled = session.factor > 0.1
        plus.isEnabled = session.factor < CGFloat(slider.maxValue)
      }
    }
    last = session
  }

  @objc private func switchCropMode() {
    guard let mode = CropSession.Mode(rawValue: modes.selectedSegment) else { return }
    canvas?.beginCrop(mode)
  }
  private func showError(_ error: Error? = nil, blocking: Bool = true) {
    errorLabel.stringValue = error?.localizedDescription ?? ""
    apply.isEnabled = error == nil || !blocking
  }
  func controlTextDidChange(_ obj: Notification) {
    guard let field = obj.object as? NSTextField, var preview = canvas?.cropSession else { return }
    do {
      try preview.set(field === widthField ? .width : .height, to: field.stringValue)
      showError()
      canvas?.updateCrop(preview)
    } catch { showError(error) }
  }
  func controlTextDidEndEditing(_ obj: Notification) {
    guard let last else { return }
    // A field that loses focus reverts an incomplete number, so it can never be applied.
    showError()
    widthField.stringValue = String(Int(last.dimensions.width))
    heightField.stringValue = String(Int(last.dimensions.height))
  }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    if selector == #selector(insertTab(_:)) || selector == #selector(insertBacktab(_:)) {
      guard canApply else {
        NSSound.beep()
        return true
      }
      let next = control === widthField ? heightField : widthField
      window?.makeFirstResponder(next)
      next.selectText(nil)
      return true
    }
    if selector == #selector(cancelOperation(_:)) {
      canvas?.cancelCrop()
      return true
    }
    if selector == #selector(insertNewline(_:)) {
      if canApply { canvas?.applyCrop() } else { NSSound.beep() }
      return true
    }
    return false
  }
  @objc private func slide() { scale(to: CGFloat((slider.doubleValue * 100).rounded() / 100)) }
  private func step(_ delta: CGFloat) {
    guard let last else { return }
    scale(
      to: max(0.1, min(CGFloat(slider.maxValue), (last.factor * 100 + delta * 10).rounded() / 100)))
  }
  private func scale(to value: CGFloat) {
    guard let canvas, var session = canvas.cropSession else { return }
    window?.makeFirstResponder(canvas)
    do {
      try session.setScale(value)
      showError()
      canvas.updateCrop(session)
    } catch {
      slider.doubleValue = Double(session.factor)
      showError(error, blocking: false)
    }
  }
}

struct CropOverlay {
  let image: CGRect
  let frame: CGRect

  // Draw in view points so handles keep the same size at every zoom level.
  func draw() {
    let mask = NSBezierPath(rect: image)
    mask.appendRect(frame)
    mask.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.52).setFill()
    mask.fill()

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 2
    shadow.shadowOffset = .zero
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.7)
    shadow.set()
    NSColor.white.setStroke()
    let border = NSBezierPath(rect: frame)
    border.lineWidth = 1.5
    border.stroke()
    let grips = NSBezierPath()
    let w = min(13, frame.width * 0.23)
    let h = min(13, frame.height * 0.23)
    for grip in CropSession.Grip.allCases {
      let p = grip.center(in: frame)
      let (x, y) = grip.axes
      if x == 0 {
        if frame.width < 44 { continue }
        grips.move(to: p - CGPoint(x: 6, y: 0))
        grips.line(to: p + CGPoint(x: 6, y: 0))
      } else if y == 0 {
        if frame.height < 44 { continue }
        grips.move(to: p - CGPoint(x: 0, y: 6))
        grips.line(to: p + CGPoint(x: 0, y: 6))
      } else {
        grips.move(to: p - CGPoint(x: CGFloat(x) * w, y: 0))
        grips.line(to: p)
        grips.line(to: p - CGPoint(x: 0, y: CGFloat(y) * h))
      }
    }
    grips.lineWidth = 5
    grips.lineCapStyle = .square
    grips.stroke()
  }
  @MainActor func installCursors(on view: NSView) {
    view.addCursorRect(image, cursor: .crosshair)
    if frame != image { view.addCursorRect(frame, cursor: .openHand) }
    for grip in CropSession.Grip.allCases.reversed() {
      let point = grip.center(in: frame)
      let w = grip.axes.x == 0 ? frame.width : 20
      let h = grip.axes.y == 0 ? frame.height : 20
      view.addCursorRect(
        CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h), cursor: grip.cursor)
    }
  }
}

extension CropSession.Grip {
  @MainActor var cursor: NSCursor {
    #if compiler(>=6.0)
      if #available(macOS 15, *) {
        let position: NSCursor.FrameResizePosition
        switch self {
        case .topLeft: position = .topLeft
        case .topRight: position = .topRight
        case .bottomRight: position = .bottomRight
        case .bottomLeft: position = .bottomLeft
        case .top: position = .top
        case .right: position = .right
        case .bottom: position = .bottom
        case .left: position = .left
        }
        return NSCursor.frameResize(position: position, directions: .all)
      }
    #endif
    return axes.x == 0 ? .resizeUpDown : axes.y == 0 ? .resizeLeftRight : .crosshair
  }
}
