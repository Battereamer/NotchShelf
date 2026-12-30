import Foundation

@MainActor
func notchMotionTests() {
  section("Notch proximity and activation")
  let notch = CGRect(x: 645.5, y: 924, width: 179, height: 32)
  func sample(_ x: CGFloat, _ y: CGFloat) -> NotchTarget {
    NotchTarget.at(CGPoint(x: x, y: y), in: notch)
  }
  check(sample(735, 910).strength == 0, "No hint at 14 pt")
  check(sample(735, 909).strength == 0, "Outside the lip")
  check(sample(632, 913).strength == 0, "Rounded corner of halo")
  check(sample(735, 917).strength == 0.5, "Smooth falloff")
  check(sample(735, 923.99).inside == false, "Hint is never an activation target")
  check(
    !sample(645, 950).inside && !sample(825, 936).inside, "Adjacent menu items cannot open shelf")
  check(sample(670, 920).bias < 0 && sample(790, 920).bias > 0, "Bulge follows the pointer")
  check(sample(735, 924).inside && sample(735, 956).inside, "Inside actual cutout")
  check(!sample(735, 957).inside && sample(735, 957).strength == 0, "Ignore stacked display")
  check(NotchTarget.at(.zero, in: .zero).strength == 0, "No phantom notch on other screens")
  check(NotchTarget.dwell > 0.09 && NotchTarget.dwell < 0.18, "Short confirmation window")
  check(
    NotchMotion.bodyWidth(count: 3, cutout: 179, screen: 1470) == 201, "Compact three-app layout")
  check(
    NotchMotion.bodyWidth(count: 50, cutout: 179, screen: 480) <= 448,
    "Limit width and scroll overflow")
  section("Jelly animation")
  for fps in [30, 60, 90, 120] {
    let dt = 1 / Double(fps)
    var m = NotchMotion()
    m.strength = 1
    m.bias = -0.8
    var high: CGFloat = 0
    for _ in 0..<fps {
      m.step(dt)
      high = max(high, m.edgeDepth + m.bulge)
    }
    check(high > 5 && high < 6.5 && m.settled, "Hint settles within 6.5 pt at \(fps) Hz")
    check(m.contentOpacity == 0, "Icons remain hidden throughout proximity")
    m.expanded = true
    m.strength = 0
    m.bias = 0
    var peak: CGFloat = 0
    for _ in 0..<fps {
      m.step(dt)
      peak = max(peak, m.edgeDepth)
    }
    check(peak > 51 && peak < 54, "Visible rebound without clipping at \(fps) Hz")
    check(m.contentOpacity == 1 && m.edgeDepth == 48 && m.settled, "Row at rest")
    m.expanded = false
    for _ in 0..<fps { m.step(dt) }
    check(m.settled && m.contentOpacity == 0 && m.edgeDepth == 0, "No ongoing close animation")
  }
  var m = NotchMotion()
  m.expanded = true
  m.step(0.05)
  let velocity = m.depth.velocity
  m.expanded = false
  m.step(0)
  check(abs(m.depth.velocity - velocity) < 0.00001, "Reversal preserves momentum")
  m.step(0.04)
  m.expanded = true
  for _ in 0..<60 { m.step(1.0 / 60) }
  check(m.settled && m.depth.value == 1, "Interrupted close can reopen")
  m.expanded = false
  m.step(0, reduced: true)
  check(m.settled && m.edgeDepth == 0, "Reduced motion snaps to destination")
}
