import AppKit
import QuartzCore

/// One top-anchored surface for both the pointer hint and the interactive row.
/// The window never grows with the spring: only its mask moves.
final class NotchPanel: NSPanel {
  override var canBecomeKey: Bool { motion.expanded }
  private let surface = NSView()
  private let maskShape = CAShapeLayer()
  private let content = NSView()
  private let strip = NSScrollView()
  private let row = NSView()
  private let divider = NSBox()
  private let message = NSTextField(labelWithString: "")
  private var buttons: [Tile] = []
  private var controls: [Tile] = []
  private var motion = NotchMotion()
  private var link: CADisplayLink?
  private var lastTick = 0.0
  private var cutout = NSRect.zero
  private var bodyWidth: CGFloat = 0
  private var isReduced = false
  var options: (() -> Void)?
  var refresh: (() -> Void)?
  var clickItem: ((Item, Bool) -> Void)?
  var expanded: Bool { motion.expanded }
  var interactiveFrame: NSRect {
    NSMakeRect(
      cutout.midX - bodyWidth / 2, cutout.minY - NotchMotion.height, bodyWidth,
      cutout.height + NotchMotion.height)
  }

  init() {
    super.init(
      contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    isFloatingPanel = true
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    ignoresMouseEvents = true
    acceptsMouseMovedEvents = true
    animationBehavior = .none
    level = .mainMenu + 2
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    appearance = NSAppearance(named: .darkAqua)
    contentView = surface
    surface.wantsLayer = true
    surface.layer?.backgroundColor = NSColor.black.cgColor
    maskShape.fillColor = NSColor.black.cgColor
    surface.layer?.mask = maskShape
    content.wantsLayer = true
    surface.addSubview(content)
    strip.drawsBackground = false
    strip.hasVerticalScroller = false
    strip.hasHorizontalScroller = false
    strip.documentView = row
    divider.boxType = .separator
    message.font = .systemFont(ofSize: 12, weight: .medium)
    message.textColor = .lightGray
    message.lineBreakMode = .byTruncatingTail
    message.alignment = .center
    let settings = Tile(NSMakeRect(0, 0, 26, 26), "管理图标与系统监控", circle: true) { [weak self] _ in
      self?.options?()
    }
    settings.image = symbol("slider.horizontal.3", 12)
    let reload = Tile(NSMakeRect(0, 0, 26, 26), "刷新隐藏图标", circle: true) { [weak self] _ in
      self?.refresh?()
    }
    reload.image = symbol("arrow.clockwise", 12)
    controls = [settings, reload]
    [strip, message, divider, settings, reload].forEach(content.addSubview)
  }

  /// The hint is click-through, cannot become key, and never reads app icons.
  func approach(_ target: NotchTarget, cutout rect: NSRect, count: Int, on screen: NSScreen) {
    guard !motion.expanded else { return }
    if target.strength == 0 && !isVisible { return }
    if !isVisible {
      layout(rect, count: count, screen: screen)
      prepare()
    }
    guard motion.strength != target.strength || (target.strength > 0 && motion.bias != target.bias)
    else { return }
    motion.approach(target)
    animate(on: screen)
  }

  func present(_ items: [Item], status: String?, cutout rect: NSRect, on screen: NSScreen) {
    let wasExpanded = motion.expanded
    let text = status ?? (items.isEmpty ? "在设置中选择折叠图标" : nil)
    layout(rect, count: text == nil ? items.count : 0, screen: screen)
    title = text ?? "NotchShelf · \(items.count)"
    message.stringValue = text ?? ""
    message.toolTip = text
    message.isHidden = text == nil
    strip.isHidden = text != nil
    if text == nil { updateItems(items, resetScroll: !wasExpanded) }
    if !isVisible { prepare() }
    guard !wasExpanded else {
      drawMotion()
      return
    }
    motion.expanded = true
    motion.strength = 0
    ignoresMouseEvents = false
    makeKey()
    animate(on: screen)
  }

  func dismiss(immediate: Bool = false) {
    guard isVisible || link != nil else { return }
    ignoresMouseEvents = true
    motion.expanded = false
    motion.strength = 0
    guard !immediate, let screen else {
      finish()
      return
    }
    animate(on: screen)
  }

  private func prepare() {
    isReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    drawMotion()
    orderFrontRegardless()
  }
  private func finish() {
    link?.invalidate()
    link = nil
    motion = NotchMotion()
    orderOut(nil)
  }

  private func layout(_ rect: NSRect, count: Int, screen: NSScreen) {
    cutout = rect
    maskShape.contentsScale = screen.backingScaleFactor
    bodyWidth = NotchMotion.bodyWidth(count: count, cutout: rect.width, screen: screen.frame.width)
    let w = bodyWidth + 2 * NotchMotion.margin
    let h = rect.height + NotchMotion.height + NotchMotion.headroom
    let next = NSMakeRect(rect.midX - w / 2, rect.maxY - h, w, h)
    if frame != next { setFrame(next, display: false) }
    surface.frame = NSMakeRect(0, 0, w, h)
    content.frame = NSMakeRect(
      NotchMotion.margin, NotchMotion.headroom, bodyWidth, NotchMotion.height)
    controls[0].setFrameOrigin(NSPoint(x: bodyWidth - 66, y: 11))
    controls[1].setFrameOrigin(NSPoint(x: bodyWidth - 36, y: 11))
    divider.frame = NSMakeRect(bodyWidth - 75, 15, 1, 18)
    strip.frame = NSMakeRect(8, 5, bodyWidth - 88, 38)
    message.frame = NSMakeRect(9, 15, bodyWidth - 90, 18)
  }

  private func updateItems(_ items: [Item], resetScroll: Bool) {
    let pitch: CGFloat = 36
    let width = max(strip.frame.width, CGFloat(items.count) * pitch)
    row.frame = NSMakeRect(0, 0, width, 38)
    if resetScroll { row.scroll(.zero) }
    while buttons.count > items.count { buttons.removeLast().removeFromSuperview() }
    for (i, item) in items.enumerated() {
      if i >= buttons.count {
        let b = Tile(NSMakeRect(0, 0, 34, 34), item.title) { _ in }
        buttons.append(b)
        row.addSubview(b)
      }
      let b = buttons[i]
      b.titleWithImage(item.title)
      b.actionBlock = { [weak self] right in self?.clickItem?(item, right) }
      if let image = item.icon?.copy() as? NSImage {
        image.size = NSMakeSize(23, 23)
        b.image = image
      } else {
        b.image = symbol("app.dashed", 18)
      }
      let x = (width - pitch * CGFloat(items.count)) / 2 + pitch * CGFloat(i) + 1
      b.setFrameOrigin(NSPoint(x: round(x), y: 2))
    }
  }

  private func animate(on screen: NSScreen) {
    if isReduced {
      motion.step(0, reduced: true)
      drawMotion()
      if !motion.expanded && motion.strength == 0 { finish() }
      return
    }
    guard link == nil else { return }
    lastTick = CACurrentMediaTime()
    let next = screen.displayLink(target: self, selector: #selector(tick(_:)))
    link = next
    next.add(to: .main, forMode: .common)
  }

  @objc private func tick(_ source: CADisplayLink) {
    let now = CACurrentMediaTime()
    motion.step(min(0.05, max(0, now - lastTick)))
    lastTick = now
    drawMotion()
    if motion.settled {
      source.invalidate()
      link = nil
      if !motion.expanded && motion.strength == 0 { finish() }
    }
  }

  private func drawMotion() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    maskShape.frame = surface.bounds
    maskShape.path = outline()
    content.alphaValue = motion.contentOpacity
    let offset = (motion.depth.value - 1) * 22
    content.setFrameOrigin(NSPoint(x: NotchMotion.margin, y: NotchMotion.headroom - offset))
  }

  private func outline() -> CGPath {
    let p = CGMutablePath()
    let w = surface.bounds.width
    let h = surface.bounds.height
    let half = min(
      w / 2 - 10,
      cutout.width / 2 + (bodyWidth - cutout.width) / 2 * max(0, motion.breadth.value) + max(
        0, motion.depth.value - 1) * 25)
    let edge = NotchEdge(
      half: half, height: cutout.height + motion.edgeDepth,
      corner: 9 + 10 * motion.progress, neck: 6 + 4 * motion.progress)
    let peak = motion.tilt.value
    let pull = motion.bulge
    // At most 1 pt per segment on the arcs and near the moving contact.
    let count = Int(ceil(edge.end))
    for i in -count...count {
      let s = CGFloat(i) * edge.end / CGFloat(count)
      if abs(s) < edge.flat - 1 && (pull == 0 || abs(s - peak) > 33) { continue }
      let v = edge.sample(s, peak: peak, pull: pull)
      let q = CGPoint(x: w / 2 + v.x, y: h - edge.height + v.y)
      if i == -count { p.move(to: q) } else { p.addLine(to: q) }
    }
    p.closeSubpath()
    return p
  }
}
