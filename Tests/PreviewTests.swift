import AppKit
import CapyBarCore

@MainActor func previewTests() {
  section("Rounded perimeter")
  let rect = CGRect(x: -89.5, y: 0, width: 179, height: 32)
  let edge = NotchEdge(half: 89.5, height: 32)
  for sign: CGFloat in [-1, 1] {
    for angle in stride(from: 0.0, through: 90.0, by: 5) {
      let a = CGFloat(angle) * .pi / 180
      let s = sign * (edge.flat + edge.corner * a)
      let tip = edge.sample(s, peak: s, pull: 6)
      let v = CGPoint(x: sign * (edge.flat + 15 * sin(a)), y: 9 - 15 * cos(a))
      let t = NotchTarget.at(v, in: rect)
      check(hypot(tip.x - v.x, tip.y - v.y) < 0.0001, "Arc follows outward normal")
      check(!t.inside && abs(t.bias - s) < 0.0001 && t.strength > 0.5, "Arc projection")
      let inner = CGPoint(x: sign * (edge.flat + 8 * sin(a)), y: 9 - 8 * cos(a))
      check(NotchTarget.at(inner, in: rect).inside, "Just inside circular edge")
      let outer = CGPoint(x: sign * (edge.flat + 24 * sin(a)), y: 9 - 24 * cos(a))
      check(NotchTarget.at(outer, in: rect).strength == 0, "Outside circular halo")
    }
    let corner = NotchTarget.at(CGPoint(x: sign * 89, y: 0.5), in: rect)
    check(!corner.inside && corner.strength > 0, "Rectangular corner never triggers")
    let side = NotchTarget.at(CGPoint(x: sign * 95.5, y: 16), in: rect)
    let point = edge.sample(side.bias, peak: side.bias, pull: 6)
    check(
      !side.inside && abs(point.x - sign * 95.5) < 0.001 && abs(point.y - 16) < 0.001,
      "Side pull is horizontal")
    var m = NotchMotion()
    m.approach(side)
    m.step(0.016)
    m.approach(NotchTarget.at(CGPoint(x: 220, y: 16), in: rect))
    m.step(0.016)
    check(m.tilt.value == side.bias, "Exit retracts at last point of contact")
  }
  for pull: CGFloat in [0, 3, 6.36] {
    let points = stride(from: edge.shoulder, through: edge.end, by: 0.25).map {
      edge.sample($0, peak: edge.shoulder, pull: pull)
    }
    check(
      zip(points, points.dropFirst()).allSatisfy { $0.x <= $1.x && $0.y < $1.y },
      "Shoulder remains smooth under side pull")
  }
  section("Monitor scheduling")
  withTestDefaults { store, _ in
    check(RefreshRate.load(store) == .one, "Default to one second")
    check(
      RefreshRate.allCases.map(\.rawValue) == [100, 200, 500, 1000], "Only the four requested rates"
    )
    for rate in RefreshRate.allCases {
      rate.save(store)
      check(RefreshRate.load(store) == rate, "Refresh setting round-trip")
      check(rate.interval(pinned: [], dashboard: false, sleeping: false) == nil, "No idle timer")
      check(
        rate.interval(pinned: [.network], dashboard: true, sleeping: true) == nil,
        "No timer in sleep")
      check(
        rate.interval(pinned: [.disk], dashboard: false, sleeping: false) == 30,
        "Disk only remains slow")
      check(
        rate.interval(pinned: [.network], dashboard: false, sleeping: false)
          == Double(rate.rawValue) / 1000, "Menu cadence")
      check(
        rate.interval(pinned: [], dashboard: true, sleeping: false)
          == Double(rate.rawValue) / 1000, "Dashboard cadence")
    }
    store.set(-1, forKey: "monitorIntervalMS")
    check(RefreshRate.load(store) == .one, "Invalid interval cannot trigger a busy loop")
  }
  section("Badges")
  func fits(_ value: String, _ width: CGFloat) -> Bool {
    (value as NSString).size(withAttributes: [.font: MetricBadge.font]).width <= width
  }
  for key in Metric.allCases where key != .network {
    check(fits(key.title, 29) && fits("100%", 29), "Labels and values fit")
  }
  for unit in 0...3 {
    for n in [0.0, 1.05, 9.98, 10, 999, 1023.4, 1023.8] {
      let text = Reading.rate(n * pow(1024.0, Double(unit)))
      check(fits(text, 32), "Rate fits in badge: " + text)
    }
  }
  check(Reading(value: "↓3.4M  ↑62K").rates == ["3.4M", "62K"], "Direction preserved")
  check(Reading().rates == ["—", "—"], "Cold start")
  section("Visibility preference, fake list only")
  let key = TrackedApplications.indicatorID
  let other = bundleKey("test.other")
  let store = FakeAllowListStore(rawList([(other, listEntry(true))]))
  let choice = IndicatorChoice(store: store)
  check(choice.hidden == false && store.writes == 0, "Default visible")
  check(choice.setHidden(true) && choice.hidden == true, "Explicit hide")
  check(choice.setHidden(true) && store.writes == 1, "Repeated enable does not rewrite")
  check(choice.setHidden(false) && choice.hidden == false, "Restore icon")
  check(
    decoded(store.value as! Data)?.entries.map(\.bundleID) == [key, "test.other"],
    "Other entry preserved")
  store.access = .needsGrant
  check(choice.hidden == nil && !choice.setHidden(true), "Reject without file access")
  store.access = .granted
  store.failWrites = true
  check(!choice.setHidden(true) && choice.hidden == false, "Write failure reported")
  store.failWrites = false
  store.value = listData([other, ["isAllowed": "wrong"]])
  check(!choice.setHidden(true) && store.writes == 3, "Malformed list blocked")
  let race = FakeAllowListStore(rawList([(other, listEntry(true))]))
  race.beforeRead = { s in
    if s.reads == 1 { s.value = listData(rawList([(other, listEntry(false))])) }
  }
  check(
    !IndicatorChoice(store: race).setHidden(true) && race.writes == 0,
    "Abort on concurrent list edits")
  section("Restart filtering, no real sessions")
  func eligible(_ id: String, _ path: String) -> Bool {
    RestartApp.eligible(id, URL(fileURLWithPath: path), own: "test.self")
  }
  check(eligible("example.app", "/Applications/Example.app"), "Independent app")
  check(!eligible("test.self", "/Applications/Shelf.app"), "Never quit self")
  check(!eligible("com.apple.finder", "/Applications/Finder.app"), "No Apple processes")
  check(!eligible("app.helper", "/Applications/A.app/Contents/LoginItems/B.app"), "No helper")
  check(!eligible("app.system", "/System/Library/Services/S.app"), "Skip system services")
  let plan = RestartPlan()
  plan.apps = ["one", "two"].map {
    RestartApp(id: $0, name: $0, url: URL(fileURLWithPath: "/test.app"), pid: -1)
  }
  check(plan.targets.isEmpty, "Menu only by default")
  plan.selection = ["two", "missing"]
  check(plan.targets.map(\.id) == ["two"], "Only named candidates")
  plan.selection = Set(plan.apps.map(\.id))
  check(plan.targets.count == 2, "Select all")
}
