import AppKit

// A label started by typing after an arrow stays on the tail side of the shaft,
// including when its width, number of lines, or font size changes while typing.
struct LabelAnchor {
  var point: CGPoint
  var direction: CGPoint?

  func placed(_ mark: Mark, in image: CGSize) -> Mark {
    var label = mark
    let fontSize = mark.font.pointSize
    let direction = direction ?? .zero
    let gap = max(5, fontSize * 0.32)
    let onRight = direction.x < 0
    let room = (onRight ? image.width - point.x : point.x) - gap
    let beside = abs(direction.x) > 0.7 && room >= min(fontSize * 6, image.width / 3)
    let limit = max(fontSize * 1.5, beside ? room : image.width - 2 * gap)
    if label.wrap == nil && label.textBounds.width > limit { label.wrap = limit }
    let box = label.textBounds
    var x = point.x
    var y = point.y
    if beside {
      x += onRight ? gap : -gap - box.width
      y -= box.height / 2
    } else if direction != .zero {
      let below = direction.y < 0
      x -= box.width / 2
      y += below ? gap : -gap - box.height
    } else {
      y -= fontSize * 0.6
    }
    label.a = CGPoint(
      x: max(0, min(image.width - box.width, x)), y: max(0, min(image.height - box.height, y)))
    label.b = label.a
    return label
  }
}

// TextKit edits at image resolution. Only this wrapper scales with the canvas, so
// wrapping, glyph positions and the insertion point stay aligned with the saved label.
final class InlineLabel: NSView, NSTextViewDelegate {
  override var isFlipped: Bool { true }
  let field = NSTextView(usingTextLayoutManager: false)
  let index: Int?
  private(set) var mark: Mark
  private let undo = UndoManager()
  private var anchor: LabelAnchor?
  private var canvas: Canvas? { superview as? Canvas }

  init(_ mark: Mark, index: Int?, anchor: LabelAnchor? = nil) {
    self.anchor = anchor
    self.mark = mark
    self.index = index
    super.init(frame: .zero)
    field.drawsBackground = false
    field.isRichText = false
    field.isHorizontallyResizable = false
    field.isVerticallyResizable = false
    field.textContainerInset = .zero
    field.textContainer?.lineFragmentPadding = 0
    field.textContainer?.widthTracksTextView = false
    field.textContainer?.heightTracksTextView = false
    field.allowsUndo = true
    field.isAutomaticQuoteSubstitutionEnabled = false
    field.isAutomaticDashSubstitutionEnabled = false
    field.isAutomaticTextReplacementEnabled = false
    field.isAutomaticSpellingCorrectionEnabled = false
    field.isContinuousSpellCheckingEnabled = false
    field.setAccessibilityLabel(mark.tool == .stamp ? "Stamp caption" : "Annotation text")
    field.string = mark.tool == .stamp && mark.text.isEmpty ? mark.stamp.rawValue : mark.text
    field.delegate = self
    addSubview(field)
    restyle(mark)
  }
  required init?(coder: NSCoder) { fatalError() }

  func focus(at point: CGPoint?, initial: NSEvent?) {
    window?.makeFirstResponder(field)
    if let initial {
      field.keyDown(with: initial)
    } else if mark.tool == .stamp {
      field.selectAll(nil)
    } else if let point {
      let i = field.characterIndexForInsertion(at: field.convert(point, from: canvas))
      field.setSelectedRange(NSRange(location: min(i, field.string.utf16.count), length: 0))
    } else {
      field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
    }
  }

  func detachAnchor() {
    mark = draft
    anchor = nil
  }

  func restyle(_ next: Mark) {
    mark = next
    let isStamp = mark.tool == .stamp
    let ink = isStamp ? NSColor.white : mark.color
    let font = isStamp ? mark.captionFont : mark.font
    let selection = field.selectedRange()
    field.font = font
    field.textColor = ink
    field.insertionPointColor = ink
    field.typingAttributes = [.font: font, .foregroundColor: ink]
    field.setSelectedRange(selection)
    position()
  }

  var draft: Mark {
    var value = mark
    if value.tool == .stamp {
      value.text = field.string.components(separatedBy: .newlines).joined(separator: " ")
    } else {
      value.text = field.string
      if let anchor, let canvas { return anchor.placed(value, in: canvas.art.size) }
      if value.wrap == nil, let canvas, index == nil || value.text != mark.text {
        let available = max(1.5 * value.font.pointSize, canvas.art.size.width - value.a.x)
        if value.textBounds.width > available { value.wrap = available }
      }
    }
    return value
  }

  func position() {
    guard let canvas, let container = field.textContainer, let layout = field.layoutManager else {
      return
    }
    let value = draft
    let isStamp = value.tool == .stamp
    let start = isStamp ? value.captionOrigin : value.a
    let font = isStamp ? value.captionFont : value.font
    if !isStamp {
      // Match the committed glyph weight without putting styling into undo,
      // the pasteboard or the user's text selection.
      let range = NSRange(location: 0, length: field.string.utf16.count)
      layout.addTemporaryAttribute(.strokeWidth, value: value.textStroke, forCharacterRange: range)
    }
    container.containerSize = CGSize(width: value.wrap ?? 100_000, height: 100_000)
    layout.ensureLayout(for: container)
    let used = layout.usedRect(for: container)
    let minHeight = layout.defaultLineHeight(for: font)
    let height = max(minHeight, used.maxY, layout.extraLineFragmentRect.maxY)
    let width = value.wrap ?? max(font.pointSize * 0.7, ceil(used.maxX) + 3)
    let size = CGSize(width: width, height: ceil(height) + 2)
    let scale = canvas.scale
    frame = CGRect(
      origin: canvas.offset + start * scale,
      size: CGSize(width: size.width * scale, height: size.height * scale))
    bounds = CGRect(origin: .zero, size: size)
    field.frame = bounds
    canvas.needsDisplay = true
    canvas.window?.invalidateCursorRects(for: canvas)
  }

  func undoManager(for view: NSTextView) -> UndoManager? { undo }
  func textDidChange(_ notification: Notification) { position() }
  func textDidEndEditing(_ notification: Notification) {
    guard let canvas else { return }
    // A click on a side grip belongs to this edit, even if the window moved focus
    // to its scroll view first. Canvas.mouseDown resolves all clicks in the image.
    if let event = NSApp.currentEvent, event.type == .leftMouseDown, event.window === window,
      canvas.visibleRect.contains(canvas.convert(event.locationInWindow, from: nil))
    {
      return
    }
    canvas.finishText(restoreFocus: false)
  }

  func textView(
    _ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?
  ) -> Bool {
    guard let replacementString, let replacing = Range(range, in: textView.string) else {
      return true
    }
    let size =
      textView.string.utf8.count - textView.string[replacing].utf8.count
      + replacementString.utf8.count
    guard size <= 65_536 else {
      NSSound.beep()
      return false
    }
    return true
  }

  func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    if selector == #selector(cancelOperation(_:))
      || (selector == #selector(insertNewline(_:))
        && (mark.tool == .stamp || NSApp.currentEvent?.modifierFlags.contains(.command) == true))
    {
      canvas?.finishText()
      return true
    }
    return false
  }
}

struct LabelControls {
  enum Handle: CaseIterable { case left, right, scale, outline }
  let rect: CGRect
  let editing: Bool
  let outlineCenter: CGPoint
  private let blue = NSColor(rgb: 0x19a8eb)

  init(content: CGRect, visible: CGRect, editing: Bool) {
    self.editing = editing
    rect = content.insetBy(dx: -10, dy: -5)
    let above = rect.minY - 19
    let y = above >= visible.minY + 14 ? above : rect.maxY + 19
    outlineCenter = CGPoint(x: rect.midX, y: y)
  }

  func point(_ handle: Handle) -> CGPoint {
    switch handle {
    case .left: return CGPoint(x: rect.minX - 3, y: rect.midY)
    case .right: return CGPoint(x: rect.maxX + 3, y: rect.midY)
    case .scale: return CGPoint(x: rect.maxX, y: rect.maxY)
    case .outline: return outlineCenter
    }
  }

  func hit(at p: CGPoint) -> Handle? {
    let options: [Handle] = editing ? [.left, .right] : Handle.allCases
    return options.first { h in (point(h) - p).length < (h == .outline ? 15 : 9) }
  }

  func draw(for mark: Mark) {
    let path = NSBezierPath()
    if editing {
      let c = mark.color
      let light = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.62
      NSColor(white: light ? 0 : 1, alpha: 0.56).setFill()
      rect.fill()
      for x in [rect.minX, rect.maxX] {
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.line(to: CGPoint(x: x, y: rect.maxY))
      }
    } else {
      path.appendRect(rect)
      for (p, size) in [(point(.scale), CGFloat(7)), (outlineCenter, CGFloat(14))] {
        let circle = NSBezierPath(ovalIn: CGRect(origin: p, size: .zero).padded(size))
        blue.setFill()
        circle.fill()
        NSColor.white.setStroke()
        circle.lineWidth = 1.8
        circle.stroke()
      }
      let symbol: NSString = "a"
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 19, weight: mark.outlined ? .medium : .bold),
        .foregroundColor: mark.outlined ? NSColor.white : blue,
        .strokeColor: NSColor.white, .strokeWidth: mark.outlined ? 0 : -6,
      ]
      let size = symbol.size(withAttributes: attrs)
      symbol.draw(
        at: outlineCenter - CGPoint(x: size.width / 2, y: size.height / 2 + 1),
        withAttributes: attrs)
    }
    for direction: CGFloat in [-1, 1] {
      let p = CGPoint(x: direction < 0 ? rect.minX : rect.maxX, y: rect.midY)
      let grip = NSBezierPath()
      grip.move(to: p - CGPoint(x: 0, y: 7))
      grip.curve(
        to: p + CGPoint(x: 0, y: 7),
        controlPoint1: p + CGPoint(x: direction * 9.5, y: -7),
        controlPoint2: p + CGPoint(x: direction * 9.5, y: 7))
      NSColor.white.setFill()
      grip.fill()
      path.append(grip)
    }
    blue.setStroke()
    path.lineWidth = 1.7
    path.stroke()
  }
}
