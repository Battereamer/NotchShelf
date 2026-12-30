import Darwin
import Foundation
import Observation

enum Metric: String, CaseIterable, Identifiable {
  case cpu, ram, disk, network
  var id: String { rawValue }
  var title: String {
    switch self {
    case .cpu: "CPU"
    case .ram: "内存"
    case .disk: "磁盘"
    case .network: "网络"
    }
  }
  var icon: String {
    switch self {
    case .cpu: "cpu"
    case .ram: "memorychip"
    case .disk: "internaldrive"
    case .network: "arrow.up.arrow.down"
    }
  }
}
struct Reading: Equatable {
  var value = "—"
  var detail = "正在采样"
  var amount: Double = 0
  static func percent(_ fraction: Double, detail: String) -> Self {
    let bounded = min(1, max(0, fraction))
    return Self(value: "\(Int((bounded * 100).rounded()))%", detail: detail, amount: bounded)
  }
  var rates: [String] {
    let halves = value.components(separatedBy: "  ")
    guard halves.count == 2 else { return ["—", "—"] }
    return halves.map { String($0.dropFirst()) }
  }
  static func rate(_ bytes: Double) -> String {
    let units = ["B", "K", "M", "G", "T"]
    var i = 0
    var n = max(0, bytes)
    // Promote before a fourth digit would push the unit off the badge.
    while n >= 999.5 && i < 4 {
      n /= 1024
      i += 1
    }
    if i == 4 && n >= 999.5 { return "1P+" }
    return String(format: n < 9.95 && i > 0 ? "%.1f" : "%.0f", n) + units[i]
  }
}

struct Probe {
  private var lastCPU: [UInt32]?
  private var lastTraffic = [String: (UInt32, UInt32)]()
  private var stamp: TimeInterval?
  private var diskDate: TimeInterval = -.infinity
  private var diskValue = Reading()
  static func usage(_ a: [UInt32], _ b: [UInt32]) -> Double? {
    guard a.count == 4, b.count == 4 else { return nil }
    let delta = zip(a, b).map { Double($1 &- $0) }
    let sum = delta.reduce(0, +)
    return sum > 0 ? 1 - delta[Int(CPU_STATE_IDLE)] / sum : nil
  }
  mutating func cpu() -> Reading {
    var info = host_cpu_load_info()
    var size = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
        host_statistics(host, HOST_CPU_LOAD_INFO, $0, &size)
      }
    }
    guard result == KERN_SUCCESS else { return Reading(detail: "CPU 数据不可用") }
    let t = info.cpu_ticks
    let next = [t.0, t.1, t.2, t.3]
    defer { lastCPU = next }
    guard let previous = lastCPU, let ratio = Self.usage(previous, next) else { return Reading() }
    return .percent(ratio, detail: "\(ProcessInfo.processInfo.activeProcessorCount) 核 · 整体使用率")
  }
  func ram() -> Reading {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var stats = vm_statistics64()
    var size = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / 4)
    let result = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
        host_statistics64(host, HOST_VM_INFO64, $0, &size)
      }
    }
    guard result == KERN_SUCCESS else { return Reading(detail: "内存数据不可用") }
    let pages =
      Double(stats.internal_page_count) - Double(stats.purgeable_count) + Double(stats.wire_count)
      + Double(stats.compressor_page_count)
    let used = max(0, pages) * Double(getpagesize())
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    return .percent(
      used / total,
      detail: String(format: "%.1f / %.0f GiB", used / 1_073_741_824, total / 1_073_741_824))
  }
  mutating func disk() -> Reading {
    let now = ProcessInfo.processInfo.systemUptime
    if now - diskDate < 30 { return diskValue }
    diskDate = now
    let url = URL(fileURLWithPath: "/System/Volumes/Data")
    guard
      let values = try? url.resourceValues(forKeys: [
        .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        .volumeAvailableCapacityKey,
      ]),
      let total = values.volumeTotalCapacity, total > 0,
      let free = values.volumeAvailableCapacityForImportantUsage
        ?? values.volumeAvailableCapacity.map(Int64.init)
    else {
      diskValue = Reading(detail: "磁盘数据不可用")
      return diskValue
    }
    diskValue = .percent(
      1 - Double(free) / Double(total),
      detail: String(format: "可用 %.1f / %.0f GB", Double(free) / 1e9, Double(total) / 1e9))
    return diskValue
  }
  mutating func network() -> Reading {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let first = head else { return Reading(detail: "网络数据不可用") }
    defer { freeifaddrs(first) }
    var current = [String: (UInt32, UInt32)]()
    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let node = p {
      let it = node.pointee
      p = it.ifa_next
      guard it.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = it.ifa_data,
        it.ifa_flags & UInt32(IFF_UP) != 0
      else { continue }
      let name = String(cString: it.ifa_name)
      guard name.hasPrefix("en") else { continue }
      let bytes = data.assumingMemoryBound(to: if_data.self).pointee
      current[name] = (bytes.ifi_ibytes, bytes.ifi_obytes)
    }
    let now = ProcessInfo.processInfo.systemUptime
    defer {
      stamp = now
      lastTraffic = current
    }
    guard let old = stamp, now > old else { return Reading() }
    var down = 0.0
    var up = 0.0
    for (name, pair) in current {
      guard let previous = lastTraffic[name] else { continue }
      down += Double(pair.0 &- previous.0) / (now - old)
      up += Double(pair.1 &- previous.1) / (now - old)
    }
    return Reading(
      value: "↓\(Reading.rate(down))  ↑\(Reading.rate(up))", detail: "下载 / 上传 · 每秒",
      amount: down + up)
  }
  mutating func sample(_ wanted: Set<Metric>) -> [Metric: Reading] {
    var output = [Metric: Reading]()
    if wanted.contains(.cpu) { output[.cpu] = cpu() } else { lastCPU = nil }
    if wanted.contains(.ram) { output[.ram] = ram() }
    if wanted.contains(.network) { output[.network] = network() } else { stamp = nil }
    if wanted.contains(.disk) { output[.disk] = disk() }
    return output
  }
}

enum RefreshRate: Int, CaseIterable {
  case tenth = 100
  case fifth = 200
  case half = 500
  case one = 1000
  var title: String {
    switch self {
    case .tenth: "0.1 秒"
    case .fifth: "0.2 秒"
    case .half: "0.5 秒"
    case .one: "1 秒"
    }
  }
  func interval(pinned: Set<Metric>, dashboard: Bool, sleeping: Bool) -> TimeInterval? {
    guard !sleeping && (dashboard || !pinned.isEmpty) else { return nil }
    if !dashboard && pinned == [.disk] { return 30 }
    return Double(rawValue) / 1000
  }
  static func load(_ store: UserDefaults) -> Self {
    Self(rawValue: store.integer(forKey: "monitorIntervalMS")) ?? .one
  }
  func save(_ store: UserDefaults) {
    store.set(rawValue, forKey: "monitorIntervalMS")
  }
}

@MainActor @Observable final class Monitor {
  var refreshRate = RefreshRate.load(.standard) {
    didSet {
      guard refreshRate != oldValue else { return }
      refreshRate.save(.standard)
      series.removeAll(keepingCapacity: true)
      reschedule()
    }
  }
  var values = [Metric: Reading]()
  var series = [Metric: [Double]]()
  var pinned: Set<Metric> = Set(
    (UserDefaults.standard.stringArray(forKey: "pinned") ?? []).compactMap(Metric.init(rawValue:)))
  {
    didSet {
      UserDefaults.standard.set(pinned.map(\.rawValue), forKey: "pinned")
      reschedule()
    }
  }
  var dashboard = false { didSet { if dashboard != oldValue { reschedule() } } }
  var sleeping = false { didSet { if sleeping != oldValue { reschedule() } } }
  @ObservationIgnored var change: (() -> Void)?
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var probe = Probe()
  func reschedule() {
    timer?.invalidate()
    timer = nil
    probe = Probe()
    guard
      let interval = refreshRate.interval(pinned: pinned, dashboard: dashboard, sleeping: sleeping)
    else {
      change?()
      return
    }
    tick()
    let timer = Timer(timeInterval: interval, repeats: true) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    timer.tolerance =
      min(0.5, interval * 0.1)
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }
  func tick() {
    let samples = probe.sample(dashboard ? Set(Metric.allCases) : pinned)
    for (key, sample) in samples where sample.value != "—" || values[key] == nil {
      values[key] = sample
      series[key, default: []].append(sample.amount)
      if series[key, default: []].count > 40 { series[key]?.removeFirst() }
    }
    change?()
  }
}
