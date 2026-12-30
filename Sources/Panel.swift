import AppKit

typealias Item = CubbyController.PanelEntry

final class Shell: NSView {
  var context: (() -> Void)?
  override func rightMouseDown(with event: NSEvent) { context?() }
  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath()
    let w = bounds.width
    let h = bounds.height
    let r: CGFloat = 32
    path.move(to: NSPoint(x: 0, y: h))
    path.curve(
      to: NSPoint(x: 16, y: h - 16), controlPoint1: NSPoint(x: 11, y: h),
      controlPoint2: NSPoint(x: 16, y: h - 5))
    path.line(to: NSPoint(x: 16, y: r))
    path.curve(
      to: NSPoint(x: 16 + r, y: 0), controlPoint1: NSPoint(x: 16, y: 12),
      controlPoint2: NSPoint(x: 28, y: 0))
    path.line(to: NSPoint(x: w - 16 - r, y: 0))
    path.curve(
      to: NSPoint(x: w - 16, y: r), controlPoint1: NSPoint(x: w - 28, y: 0),
      controlPoint2: NSPoint(x: w - 16, y: 12))
    path.line(to: NSPoint(x: w - 16, y: h - 16))
    path.curve(
      to: NSPoint(x: w, y: h), controlPoint1: NSPoint(x: w - 16, y: h - 5),
      controlPoint2: NSPoint(x: w - 11, y: h))
    path.close()
    NSColor.black.setFill()
    path.fill()
  }
}

final class Tile: NSButton {
  var actionBlock: ((Bool) -> Void)?
  private var hovering = false
  private let circle: Bool
  init(_ frame: NSRect, _ title: String, circle: Bool = false, handler: @escaping (Bool) -> Void) {
    self.circle = circle
    super.init(frame: frame)
    isBordered = false
    setButtonType(.momentaryChange)
    titleWithImage(title)
    focusRingType = .none
    wantsLayer = true
    layer?.cornerRadius = circle ? frame.height / 2 : 12
    imagePosition = .imageOnly
    imageScaling = .scaleNone
    contentTintColor = .white
    actionBlock = handler
    target = self
    action = #selector(invokeAction)
    paint()
  }
  required init?(coder: NSCoder) { fatalError() }
  func titleWithImage(_ name: String) {
    toolTip = name
    setAccessibilityLabel(name)
  }
  private func paint() {
    layer?.backgroundColor = NSColor(white: hovering ? 0.24 : (circle ? 0.14 : 0), alpha: 1).cgColor
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas { removeTrackingArea(area) }
    addTrackingArea(
      NSTrackingArea(
        rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
    )
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseEntered(with event: NSEvent) {
    hovering = true
    paint()
  }
  override func mouseExited(with event: NSEvent) {
    hovering = false
    paint()
  }
  override func rightMouseDown(with event: NSEvent) { actionBlock?(true) }
  @objc func invokeAction() {
    actionBlock?(NSApp.currentEvent?.modifierFlags.contains(.control) == true)
  }
}

@MainActor func symbol(_ name: String, _ size: CGFloat = 16) -> NSImage? {
  NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(
    .init(pointSize: size, weight: .medium))
}

final class Shelf: NSPanel {
  override var canBecomeKey: Bool { true }
  let shell = Shell()
  let strip = NSScrollView()
  let row = NSView()
  let message = NSTextField(labelWithString: "")
  var controls: [Tile] = []
  var options: (() -> Void)?
  var refresh: (() -> Void)?
  var clickItem: ((Item, Bool) -> Void)?
  var hit: NSRect = .zero
  var notchHeight: CGFloat = 0
  let heading = NSTextField(labelWithString: "NotchShelf")
  let mark = NSImageView()
  var buttons: [Tile] = []
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    isFloatingPanel = true
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    level = .mainMenu + 2
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    appearance = NSAppearance(named: .darkAqua)
    contentView = shell
    shell.context = { [weak self] in self?.options?() }
    heading.font = .systemFont(ofSize: 16, weight: .semibold)
    heading.textColor = .white
    mark.image = symbol("ellipsis.rectangle", 15)
    mark.contentTintColor = .white
    message.textColor = .lightGray
    message.alignment = .center
    message.font = .systemFont(ofSize: 13)
    strip.drawsBackground = false
    strip.hasVerticalScroller = false
    strip.hasHorizontalScroller = false
    strip.documentView = row
    let menu = Tile(NSMakeRect(0, 0, 35, 35), "管理图标与系统监控", circle: true) { [weak self] _ in
      self?.options?()
    }
    menu.image = symbol("slider.horizontal.3")
    let reload = Tile(NSMakeRect(0, 0, 35, 35), "刷新隐藏图标", circle: true) { [weak self] _ in
      self?.refresh?()
    }
    reload.image = symbol("arrow.clockwise")
    controls = [menu, reload]
    [mark, heading, menu, reload, strip, message].forEach(shell.addSubview)
  }
  func position(_ screen: NSScreen, count: Int, anchor: NSRect? = nil) {
    let frame = screen.frame
    let left = screen.auxiliaryTopLeftArea?.maxX ?? frame.midX - 75
    let right = screen.auxiliaryTopRightArea?.minX ?? frame.midX + 75
    notchHeight = anchor == nil ? screen.safeAreaInsets.top : 0
    let mid = (left + right) / 2
    hit = NSMakeRect(
      left, frame.maxY - max(6, notchHeight + 3), right - left, max(6, notchHeight + 3))
    let w = min(frame.width - 12, max(532, min(872, CGFloat(count) * 49 + 88)))
    let h = 126 + notchHeight
    let x = min(frame.maxX - w, max(frame.minX, (anchor?.midX ?? mid) - w / 2))
    let top = anchor?.minY ?? frame.maxY
    setFrame(NSMakeRect(round(x), top - h, w, h), display: true)
    shell.frame = NSMakeRect(0, 0, w, h)
    shell.needsDisplay = true
    mark.frame = NSMakeRect(38, 86, 22, 22)
    heading.frame = NSMakeRect(68, 85, 220, 23)
    controls[0].setFrameOrigin(NSPoint(x: w - 118, y: 80))
    controls[1].setFrameOrigin(NSPoint(x: w - 73, y: 80))
    strip.frame = NSMakeRect(40, 13, w - 80, 48)
    message.frame = NSMakeRect(30, 27, w - 60, 20)
    layoutRow()
  }
  func layoutRow() {
    let pitch = min(62, max(49, strip.frame.width / CGFloat(max(buttons.count, 1))))
    let width = CGFloat(buttons.count) * pitch
    row.frame = NSMakeRect(0, 0, max(width, strip.frame.width), 48)
    for (i, b) in buttons.enumerated() {
      b.setFrameOrigin(
        NSPoint(x: round((row.frame.width - width) / 2 + (CGFloat(i) + 0.5) * pitch - 22), y: 2))
    }
  }
  func status(_ value: String) {
    title = value.isEmpty ? "NotchShelf · \(buttons.count)" : value
    message.stringValue = value
    message.isHidden = value.isEmpty
    strip.isHidden = !value.isEmpty
  }
  func showItems(_ items: [Item]) {
    for button in buttons { button.removeFromSuperview() }
    buttons = items.map { item in
      let tile = Tile(NSMakeRect(0, 0, 44, 44), item.title) { [weak self] right in
        self?.clickItem?(item, right)
      }
      tile.image = fallback(item)
      row.addSubview(tile)
      return tile
    }
    layoutRow()
    status(items.isEmpty ? "点右上角的设置按钮，选择要折叠的图标" : "")
  }
  private func fallback(_ item: Item) -> NSImage? {
    guard let image = item.icon,
      let icon = image.copy() as? NSImage
    else { return symbol("app.dashed", 20) }
    icon.size = NSMakeSize(25, 25)
    return icon
  }
}
