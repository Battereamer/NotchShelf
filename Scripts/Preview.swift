// Compile next to NotchPanel in the same file to sample its real path and row offscreen.
// The preview does not start the menu bar engine or request any privileges.
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum CubbyController {
  struct PanelEntry {
    let title: String
    let icon: NSImage?
  }
}

extension NotchPanel {
  func prepareSample(_ screen: NSScreen) {
    let apps = ["UURemote", "Clash Verge", "OneDrive"].map { name in
      Item(title: name, icon: NSWorkspace.shared.icon(forFile: "/Applications/\(name).app"))
    }
    layout(NSMakeRect(150.5, 128, 179, 32), count: apps.count, screen: screen)
    updateItems(apps, resetScroll: true)
    message.isHidden = true
    drawMotion()
    surface.layoutSubtreeIfNeeded()
    surface.displayIfNeeded()
  }

  func sample(_ sample: NotchMotion, context: CGContext) {
    motion = sample
    drawMotion()
    surface.layoutSubtreeIfNeeded()
    surface.displayIfNeeded()
    context.saveGState()
    context.translateBy(x: frame.minX, y: frame.minY)
    context.addPath(outline())
    context.clip()
    context.setFillColor(NSColor.black.cgColor)
    context.fill(surface.bounds)
    if motion.contentOpacity > 0 {
      context.setAlpha(motion.contentOpacity)
      let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
      content.cacheDisplay(in: content.bounds, to: rep)
      context.draw(rep.cgImage!, in: content.frame)
    }
    context.restoreGState()
  }
}

@main struct Preview {
  static let duration = 7.6
  static func pointer(_ seconds: Double) -> CGPoint {
    // Coordinates measured down from the physical top of the screen.
    let stops: [(Double, Double, Double)] = [
      (0, 104, 84), (0.5, 142, 38), (0.82, 150, 32.5), (1.05, 150, 32.5),
      (1.35, 147, 24), (1.65, 147, 15), (1.88, 147, 23), (2.14, 150, 32),
      (2.44, 159, 35), (2.65, 181, 35), (3.54, 300, 35), (3.78, 321, 35),
      (4.06, 330, 32), (4.34, 333, 23), (4.62, 333, 14), (4.98, 333, 24),
      (5.27, 330, 32.5), (5.53, 313, 44), (5.92, 265, 36), (6.15, 248, 21),
      (6.47, 248, 21), (6.82, 176, 58), (7.26, 104, 84), (duration, 104, 84),
    ]
    for (a, b) in zip(stops, stops.dropFirst()) where seconds <= b.0 {
      let t = (seconds - a.0) / (b.0 - a.0)
      let k = t * t * (3 - 2 * t)
      return CGPoint(x: a.1 + (b.1 - a.1) * k, y: 160 - (a.2 + (b.2 - a.2) * k))
    }
    return .zero
  }
  @MainActor static func main() throws {
    _ = NSApplication.shared
    try previews()
    let shelf = NotchPanel()
    shelf.prepareSample(NSScreen.main!)
    let frames = Int(duration * 50)
    let file = URL(fileURLWithPath: "Preview/NotchShelf-v3.gif")
    let dst = CGImageDestinationCreateWithURL(
      file as CFURL, UTType.gif.identifier as CFString, frames, nil)!
    CGImageDestinationSetProperties(
      dst, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    let rect = NSMakeRect(150.5, 128, 179, 32)
    var entered: Double?
    var left: Double?
    var model = NotchMotion()
    for i in 0..<frames {
      try autoreleasepool {
        let time = Double(i) / 50
        let mouse = pointer(time)
        let near = NotchTarget.at(mouse, in: rect)
        if !model.expanded {
          entered = near.inside ? (entered ?? time) : nil
          if let entered, time - entered >= NotchTarget.dwell { model.expanded = true }
        } else {
          left =
            shelf.interactiveFrame.insetBy(dx: -3, dy: -4).contains(mouse) ? nil : (left ?? time)
          if let left, time - left >= 0.32 {
            model.expanded = false
            entered = nil
          }
        }
        if model.expanded { model.strength = 0 } else { model.approach(near) }
        model.step(0.02)
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: 960, pixelsHigh: 320, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)!
        let gc = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = gc
        let ctx = gc.cgContext
        ctx.scaleBy(x: 2, y: 2)
        NSGradient(
          starting: NSColor(srgbRed: 0.16, green: 0.41, blue: 0.65, alpha: 1),
          ending: NSColor(srgbRed: 0.51, green: 0.76, blue: 0.84, alpha: 1))!.draw(
            in: NSMakeRect(0, 0, 480, 160), angle: 30)
        NSColor.white.withAlphaComponent(0.12).setFill()
        NSMakeRect(0, 128, 480, 32).fill()
        func label(_ s: String, _ x: CGFloat, _ y: CGFloat, weight: NSFont.Weight) {
          (s as NSString).draw(
            at: NSPoint(x: x, y: y),
            withAttributes: [
              .font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: NSColor.white,
            ])
        }
        label("Finder", 38, 136, weight: .semibold)
        label("14:24", 425, 136, weight: .medium)
        for (name, x) in [("apple.logo", 14), ("wifi", 400)] {
          if let image = symbol(name, 13) {
            let f = NSMakeRect(
              CGFloat(x), 144 - image.size.height / 2, image.size.width, image.size.height)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            image.draw(in: f)
            NSColor.white.setFill()
            f.fill(using: .sourceAtop)
            ctx.endTransparencyLayer()
          }
        }
        MetricBadge.paint(
          .network, Reading(value: "↓3.4M  ↑62K"), in: NSMakeRect(348, 128, 46, 32), dark: true)
        shelf.sample(model, context: ctx)
        if !near.inside {
          let arrow = NSCursor.arrow
          arrow.image.draw(
            at: NSPoint(
              x: mouse.x - arrow.hotSpot.x, y: mouse.y - arrow.image.size.height + arrow.hotSpot.y),
            from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.current = nil
        if [0, 50, 81, 110, 148, 206, 230, 267, 318, 379].contains(i) {
          try rep.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: ".build/notch-v3/frame\(i).png"))
        }
        CGImageDestinationAddImage(
          dst, rep.cgImage!,
          [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.02]] as CFDictionary)
      }
    }
    precondition(CGImageDestinationFinalize(dst))
  }
}

@MainActor func previews() throws {
  func render(_ name: String, _ width: Int, _ height: Int, draw: () -> Void) throws {
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width * 2, pixelsHigh: height * 2, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gc
    gc.cgContext.scaleBy(x: 2, y: 2)
    draw()
    NSGraphicsContext.current = nil
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "Preview/" + name + ".png"))
  }
  try render("Metrics-v3", 468, 162) {
    for dark in [true, false] {
      let y: CGFloat = dark ? 0 : 81
      let bg =
        dark
        ? NSColor(srgbRed: 0.09, green: 0.13, blue: 0.19, alpha: 1)
        : NSColor(srgbRed: 0.93, green: 0.95, blue: 0.98, alpha: 1)
      let ink = dark ? NSColor.white : NSColor.black
      bg.setFill()
      NSMakeRect(0, y, 468, 81).fill()
      for (index, rate) in ["↓0B  ↑0B", "↓3.4M  ↑62K", "↓999M  ↑9.8G"].enumerated() {
        var x: CGFloat = [24, 117, 298][index]
        let keys: [Metric] = index == 0 ? [.network] : Metric.allCases
        for metric in keys {
          let v: [Metric: String] = [.cpu: "19%", .ram: "72%", .disk: "100%", .network: rate]
          let w = MetricBadge.width(metric)
          MetricBadge.paint(
            metric, Reading(value: v[metric]!), in: NSMakeRect(x, y + 33, w, 32), dark: dark)
          x += w
        }
        let text = ["仅网速", "四项常驻", "高速传输"][index]
        (text as NSString).draw(
          at: NSPoint(x: [28, 120, 301][index], y: y + 10),
          withAttributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: ink.withAlphaComponent(0.63),
          ])
      }
      ink.withAlphaComponent(0.17).setFill()
      for x: CGFloat in [94, 277] { NSMakeRect(x, y + 15, 0.5, 51).fill() }
    }
  }
  let plan = RestartPlan()
  plan.apps = ["UURemote", "Clash Verge", "OneDrive"].map { name in
    RestartApp(
      id: name, name: name, url: URL(fileURLWithPath: "/Applications/" + name + ".app"), pid: -1)
  }
  plan.selection = Set(plan.apps.map(\.id))
  let view = NSHostingView(
    rootView: VStack(alignment: .leading, spacing: 0) {
      RefreshRow(rate: .constant(.tenth)).padding(24)
      Divider()
      IndicatorRow(enabled: true, hidden: .constant(false)).padding(24).frame(
        width: 430, alignment: .leading)
      Divider()
      RestartSheet(plan: plan) {}
    }.frame(width: 430).background(Color(nsColor: .windowBackgroundColor)).environment(
      \.colorScheme, .light))
  view.appearance = NSAppearance(named: .aqua)
  let size = view.fittingSize
  let win = NSWindow(
    contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered,
    defer: false)
  win.contentView = view
  view.layoutSubtreeIfNeeded()
  view.displayIfNeeded()
  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
  view.cacheDisplay(in: view.bounds, to: bitmap)
  try bitmap.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: "Preview/Options-v3.png"))
}
