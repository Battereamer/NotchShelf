import AppKit

/// A fixed-size, click-through drawing inside the status button. Redraw on
/// appearance changes even when the reading itself hasn't changed.
@MainActor final class MetricBadge: NSView {
  let metric: Metric
  var reading = Reading() { didSet { if oldValue.value != reading.value { needsDisplay = true } } }
  static func width(_ key: Metric) -> CGFloat { key == .network ? 46 : 32 }
  static let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
  init(_ key: Metric) {
    metric = key
    super.init(frame: NSMakeRect(0, 0, Self.width(key), 22))
    autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
  override func draw(_ dirtyRect: NSRect) {
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    Self.paint(metric, reading, in: bounds, dark: dark)
  }
  static func paint(_ key: Metric, _ reading: Reading, in rect: NSRect, dark: Bool) {
    let ink = dark ? NSColor.white : NSColor.black
    let lines = key == .network ? reading.rates : [key.title, reading.value]
    let left = rect.midX - width(key) / 2 + (key == .network ? 4 : 3)
    for (i, line) in lines.enumerated() {
      let y = rect.midY - CGFloat(i) * 10 - 1
      if key == .network {
        let color: NSColor =
          i == 0
          ? (dark
            ? NSColor(srgbRed: 0.29, green: 0.91, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.32, blue: 0.65, alpha: 1))
          : (dark
            ? NSColor(srgbRed: 1, green: 0.72, blue: 0.34, alpha: 1)
            : NSColor(srgbRed: 0.70, green: 0.23, blue: 0, alpha: 1))
        let path = NSBezierPath()
        let x = left + 3
        let tip = y + (i == 0 ? 2 : 9)
        let dir: CGFloat = i == 0 ? 1 : -1
        path.move(to: NSPoint(x: x, y: tip + 7 * dir))
        path.line(to: NSPoint(x: x, y: tip))
        path.move(to: NSPoint(x: x - 2.5, y: tip + 2.5 * dir))
        path.line(to: NSPoint(x: x, y: tip))
        path.line(to: NSPoint(x: x + 2.5, y: tip + 2.5 * dir))
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        (dark ? NSColor.black : NSColor.white).withAlphaComponent(0.30).setStroke()
        path.lineWidth = 2.35
        path.stroke()
        path.lineWidth = 1.35
        color.setStroke()
        path.stroke()
      }
      (line as NSString).draw(
        at: NSPoint(x: left + (key == .network ? 10 : 0), y: y),
        withAttributes: [.font: font, .foregroundColor: ink])
    }
  }
}
