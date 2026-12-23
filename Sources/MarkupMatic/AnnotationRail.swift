import AppKit

// A group temporarily uses the rail itself. No window or event monitor intervenes
// between choosing the active tool and drawing the next annotation.
final class AnnotationRail: NSView {
  weak var editor: Editor?
  override var isFlipped: Bool { true }
  private enum Group { case shapes, ink, stamps, colors, sizes }
  private let groups: [[Tool]] = [
    [.arrow], [.text], [.rectangle, .rounded, .ellipse, .line], [.marker, .highlight],
    [.stamp], [.mosaic], [.crop],
  ]
  private let colors = [
    ("Red", 0xff321e), ("Orange", 0xff921c), ("Yellow", 0xffde16), ("Green", 0x22c544),
    ("Blue", 0x1684ff), ("Pink", 0xff2470), ("White", 0xffffff), ("Black", 0),
  ]
  static let sizes: [CGFloat] = [2, 4, 6, 10, 16]
  private var tools: [Tool] = [.arrow, .text, .rectangle, .marker, .stamp, .mosaic, .crop]
  private var buttons: [RailButton] = []
  private var options: [RailButton] = []
  private var group: Group?
  private var pinned = false
  private var tracking: NSTrackingArea?

  override init(frame: CGRect) {
    super.init(frame: frame)
    for (i, tool) in tools.enumerated() {
      let b = RailButton(tool.rawValue, icon: .tool(tool)) { [weak self] in self?.activate(i) }
      b.disclosure = groups[i].count > 1 || tool == .stamp
      buttons.append(b)
    }
    for (label, group, icon) in [
      ("Color", Group.colors, RailIcon.swatch(0xff321e)), ("Size", .sizes, .weight(6)),
    ] {
      let b = RailButton(label, icon: icon) { [weak self] in self?.show(group) }
      b.disclosure = true
      buttons.append(b)
    }
    for b in buttons { addSubview(b) }
  }
  required init?(coder: NSCoder) { fatalError() }

  private func activate(_ i: Int) {
    let tool = tools[i]
    editor?.select(tool)
    if tool == .stamp {
      show(.stamps)
    } else if tool.isInk {
      show(.ink)
    } else if groups[i].count > 1 {
      show(.shapes)
    }
  }

  func update(_ canvas: Canvas) {
    let focus = canvas.focusedMark
    let color = focus?.rgb ?? canvas.rgb
    let width = focus?.width ?? canvas.width
    let inCrop = canvas.cropSession != nil
    if inCrop { dismiss(force: true) }
    for (i, set) in groups.enumerated() {
      if set.contains(canvas.tool) { tools[i] = canvas.tool }
      let tool = tools[i]
      let b = buttons[i]
      b.icon = tool == .stamp ? .stamp(canvas.stamp, colored: false) : .tool(tool)
      b.active = tool == canvas.tool
      b.isEnabled = tool != .mosaic || canvas.art.base != nil
      b.setAccessibilityLabel(tool.rawValue)
      b.toolTip = tool.help + (b.disclosure ? "  ·  More tools" : "")
    }
    buttons[7].icon = .swatch(color)
    buttons[8].icon = .weight(width)
    for i in [7, 8] { buttons[i].isEnabled = !inCrop }
    for b in options {
      switch b.icon {
      case .tool(let tool): b.active = tool == canvas.tool
      case .stamp(let stamp, _):
        b.active = stamp == canvas.stamp
        b.icon = .stamp(stamp, colored: !b.active)
      case .swatch(let rgb): b.active = rgb == color
      case .weight(let n): b.active = width == n
      case .pin: b.active = pinned
      default: break
      }
    }
  }

  private func show(_ next: Group) {
    guard let editor else { return }
    dismiss(force: true)
    group = next
    for b in buttons { b.isHidden = true }
    func add(_ label: String, _ icon: RailIcon, _ action: @escaping () -> Void) {
      let button = RailButton(label, icon: icon, run: action)
      options.append(button)
      addSubview(button)
    }
    add("Back to tools", .back) { [weak self] in self?.dismiss(force: true) }
    add("Pin palette", .pin) { [weak self] in
      guard let self else { return }
      pinned.toggle()
      let b = options[1]
      b.active = pinned
      b.toolTip = pinned ? "Unpin palette" : "Pin palette"
      b.setAccessibilityLabel(b.toolTip)
      if !pinned { dismiss() }
    }
    switch next {
    case .shapes, .ink:
      for tool in groups[next == .shapes ? 2 : 3] {
        add(tool.rawValue, .tool(tool)) { [weak self] in
          self?.editor?.canvas.choose(tool)
          self?.dismiss()
        }
        options.last?.toolTip = tool.help
      }
    case .stamps:
      for stamp in Stamp.allCases {
        add(stamp.rawValue, .stamp(stamp, colored: true)) { [weak self] in
          self?.editor?.canvas.stamp = stamp
          self?.editor?.canvas.choose(.stamp)
          self?.dismiss()
        }
      }
    case .colors:
      for (name, rgb) in colors {
        add(name, .swatch(rgb)) { [weak self] in
          self?.editor?.setColor(rgb)
          self?.dismiss()
        }
      }
      add("Custom Color…", .custom) { [weak self] in
        self?.editor?.customColor()
        self?.dismiss()
      }
    case .sizes:
      let labels = ["Smallest", "Small", "Medium", "Large", "Largest"]
      for (i, n) in Self.sizes.enumerated() {
        add(labels[i], .weight(n)) { [weak self] in
          self?.editor?.setSize(i)
          self?.dismiss()
        }
        options.last?.toolTip = labels[i] + "  ⌥⌘\(i + 1)"
      }
    }
    update(editor.canvas)
    needsLayout = true
    needsDisplay = true
  }

  @discardableResult func dismiss(force: Bool = false) -> Bool {
    guard group != nil && (force || !pinned) else { return false }
    group = nil
    pinned = false
    for b in options { b.removeFromSuperview() }
    options.removeAll()
    for b in buttons { b.isHidden = false }
    needsLayout = true
    needsDisplay = true
    return true
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let next = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
      owner: self)
    addTrackingArea(next)
    tracking = next
  }
  override func mouseExited(with event: NSEvent) { dismiss() }
  override func mouseDown(with event: NSEvent) { dismiss() }

  private var rowHeight: CGFloat {
    min(43, floor((bounds.height - 18) / CGFloat(max(9, options.count))))
  }
  private var top: CGFloat {
    floor((bounds.height - rowHeight * CGFloat(max(9, options.count)) - 12) / 2)
  }
  override func layout() {
    super.layout()
    let pad: CGFloat = group == .ink ? 1 : group == .stamps ? 2 : 0
    for (i, b) in (group == nil ? buttons : options).enumerated() {
      let gap: CGFloat = group == nil ? (i >= 7 ? 12 : 0) : (i >= 2 ? 12 + rowHeight * pad : 0)
      b.frame = CGRect(
        x: 7, y: top + rowHeight * CGFloat(i) + gap, width: 43, height: rowHeight - 1)
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.labelColor.withAlphaComponent(0.18).setFill()
    let y = top + rowHeight * (group == nil ? 7 : 2) + 5
    CGRect(x: 11, y: y, width: 35, height: 1).fill()
  }
}
