// A foreground-free process without NSStatusItems. No preferences or real menu changes.
import AppKit
import Darwin

@main struct MeasureMetrics {
  static func cpu() -> Double {
    var usage = rusage()
    precondition(getrusage(RUSAGE_SELF, &usage) == 0)
    return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
      + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
  }
  static func rss() -> Double {
    var info = mach_task_basic_info()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &n)
      }
    }
    precondition(result == KERN_SUCCESS)
    return Double(info.resident_size) / 1_048_576
  }
  @MainActor static func main() {
    _ = NSApplication.shared
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 284, pixelsHigh: 44, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    ctx.cgContext.scaleBy(x: 2, y: 2)
    var probe = Probe()
    var series = [Metric: [Double]]()
    var readings = [Metric: Reading]()
    @MainActor func tick(_ keys: Set<Metric>) {
      autoreleasepool {
        let values = probe.sample(keys)
        NSGraphicsContext.current = ctx
        ctx.cgContext.clear(CGRect(x: 0, y: 0, width: 142, height: 22))
        var x: CGFloat = 0
        for key in Metric.allCases {
          guard let v = values[key] else { continue }
          readings[key] = v
          series[key, default: []].append(v.amount)
          if series[key, default: []].count > 40 { series[key]?.removeFirst() }
          let width = MetricBadge.width(key)
          MetricBadge.paint(key, v, in: CGRect(x: x, y: 0, width: width, height: 22), dark: true)
          x += width
        }
        ctx.flushGraphics()
        NSGraphicsContext.current = nil
      }
    }
    let full = Set(Metric.allCases)
    for _ in 0..<20 { tick(full) }
    print(
      "mode,interval,samples,elapsed_s,cpu_ms,single_core_percent,rss_start_MiB,rss_end_MiB,max_late_ms"
    )
    fflush(nil)
    for rate in RefreshRate.allCases {
      let seconds = Double(rate.rawValue) / 1000
      for keys: Set<Metric> in [[.network], full] {
        probe = Probe()
        tick(keys)
        let n = Int((16.0 / seconds).rounded())
        let startRSS = rss()
        let startCPU = cpu()
        let start = ProcessInfo.processInfo.systemUptime
        var late = 0.0
        for i in 1...n {
          let due = start + Double(i) * seconds
          let wait = due - ProcessInfo.processInfo.systemUptime
          if wait > 0 { Thread.sleep(forTimeInterval: wait) }
          late = max(late, ProcessInfo.processInfo.systemUptime - due)
          tick(keys)
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        let cost = cpu() - startCPU
        let label = keys.count == 1 ? "network" : "all"
        print(
          label
            + String(
              format: ",%.1f,%d,%.3f,%.3f,%.4f,%.2f,%.2f,%.3f", seconds, n, elapsed, cost * 1000,
              cost * 100 / elapsed, startRSS, rss(), late * 1000))
        fflush(nil)
      }
    }
  }
}
