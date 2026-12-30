import AppKit
import Foundation

let folder = URL(fileURLWithPath: ".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = pt * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let outside = NSBezierPath(
      roundedRect: NSMakeRect(94, 94, 836, 836), xRadius: 194, yRadius: 194)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSMakeSize(0, -12)
    shadow.shadowBlurRadius = 26
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
    shadow.set()
    NSColor.black.setFill()
    outside.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [
      NSColor(srgbRed: 0.24, green: 0.95, blue: 0.8, alpha: 1),
      NSColor(srgbRed: 0.04, green: 0.58, blue: 0.74, alpha: 1),
      NSColor(srgbRed: 0.09, green: 0.24, blue: 0.53, alpha: 1),
    ])!.draw(in: outside, angle: -64)
    let body = NSBezierPath(roundedRect: NSMakeRect(198, 282, 628, 464), xRadius: 108, yRadius: 108)
    NSColor.white.withAlphaComponent(0.55).setStroke()
    body.lineWidth = 10
    body.stroke()
    NSGradient(colors: [
      NSColor(srgbRed: 0.03, green: 0.07, blue: 0.15, alpha: 1),
      NSColor(srgbRed: 0.08, green: 0.16, blue: 0.27, alpha: 1),
    ])!.draw(in: body, angle: 90)
    let island = NSBezierPath(roundedRect: NSMakeRect(365, 610, 294, 184), xRadius: 65, yRadius: 65)
    NSColor(srgbRed: 0.18, green: 0.84, blue: 0.8, alpha: 1).setFill()
    island.fill()
    for (i, h) in [76, 162, 110, 202, 89].enumerated() {
      let bar = NSBezierPath(
        roundedRect: NSMakeRect(313 + CGFloat(86 * i), 370, 54, CGFloat(h)), xRadius: 27,
        yRadius: 27)
      (i == 3 ? NSColor(srgbRed: 0.29, green: 1, blue: 0.83, alpha: 1) : NSColor.white).setFill()
      bar.fill()
    }
    ctx.flushGraphics()
    NSGraphicsContext.current = nil
    let name = "icon_\(pt)x\(pt)" + (scale == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
