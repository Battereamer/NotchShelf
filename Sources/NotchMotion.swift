import Foundation

/// Distance along the perimeter from bottom centre. Both hit testing and the
/// animated mask use the same straight segments and tangent quarter circles.
struct NotchEdge {
  let half: CGFloat
  let height: CGFloat
  var corner: CGFloat = 9
  var neck: CGFloat = 6
  var flat: CGFloat { half - corner }
  var side: CGFloat { flat + corner * .pi / 2 }
  var shoulder: CGFloat { side + height - corner - neck }
  var end: CGFloat { shoulder + neck * .pi / 2 }

  // Position relative to bottom centre, y up, plus unit outward normal.
  func sample(_ s: CGFloat, peak: CGFloat, pull: CGFloat) -> CGPoint {
    let u = abs(s)
    let sign: CGFloat = s < 0 ? -1 : 1
    let x: CGFloat
    let y: CGFloat
    let nx: CGFloat
    let ny: CGFloat
    if u <= flat {
      (x, y, nx, ny) = (u, 0, 0, -1)
    } else if u < side {
      let a = (u - flat) / corner
      (nx, ny) = (sin(a), -cos(a))
      (x, y) = (flat + corner * nx, corner + corner * ny)
    } else if u <= shoulder {
      (x, y, nx, ny) = (half, corner + u - side, 1, 0)
    } else {
      let a = (u - shoulder) / neck
      (nx, ny) = (cos(a), -sin(a))
      (x, y) = (half + neck * (1 - nx), height - neck - neck * ny)
    }
    let contact = min(shoulder, max(-shoulder, peak))
    // Translate the concave shoulder as a unit. Displacing its normals by
    // nearly its radius would pinch the top into a cusp during side pulls.
    let t = min(1, abs(sign * min(u, shoulder) - contact) / 32)
    let weight = (1 - t * t) * (1 - t * t) * (1 - t * t)
    let taper = min(1, max(0, (end - min(u, shoulder)) / 12))
    let d = pull * weight * taper * taper * (3 - 2 * taper)
    if u >= shoulder { return CGPoint(x: sign * (x + d), y: y) }
    return CGPoint(x: sign * (x + d * nx), y: y + d * ny)
  }

  // Signed distance (negative inside), plus the closest perimeter location.
  func project(_ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) {
    // Beyond the concave shoulder, compare the two endpoints explicitly.
    if x >= half + neck {
      let top = hypot(x - half - neck, y - height)
      let sy = min(height - neck, max(corner, y))
      if y >= corner && top < hypot(x - half, y - sy) { return (top, end) }
      if y >= height - neck { return (hypot(x - half, y - sy), shoulder) }
    }
    if y > height - neck && x >= half {
      let dx = max(0, half + neck - x)
      let dy = y - height + neck
      return (neck - hypot(dx, dy), shoulder + neck * atan2(dy, dx))
    }
    if y >= height - neck && x < half {
      if y <= half - x { return (-y, x) }
      let dx = half + neck - x
      let dy = y - height + neck
      return (neck - hypot(dx, dy), shoulder + neck * atan2(dy, dx))
    }
    if x <= flat && (y <= corner || y <= half - x) { return (-y, x) }
    if y >= corner { return (x - half, side + y - corner) }
    let dx = x - flat
    let dy = corner - y
    return (hypot(dx, dy) - corner, flat + corner * atan2(dx, dy))
  }
}

struct NotchTarget: Equatable {
  static let radius: CGFloat = 14
  static let dwell = 0.115
  let strength: CGFloat
  let bias: CGFloat
  let inside: Bool

  static func at(_ point: CGPoint, in bounds: CGRect) -> Self {
    let none = Self(strength: 0, bias: 0, inside: false)
    guard bounds.width >= 18, bounds.height >= 15, point.y <= bounds.maxY,
      bounds.insetBy(dx: -radius - 6, dy: -radius).contains(point)
    else { return none }
    let edge = NotchEdge(half: bounds.width / 2, height: bounds.height)
    let x = point.x - bounds.midX
    let y = point.y - bounds.minY
    let (distance, arc) = edge.project(abs(x), y)
    let t = max(0, 1 - max(0, distance) / radius)
    guard t > 0 else { return none }
    return Self(
      strength: t * t * (3 - 2 * t), bias: x < 0 ? -arc : arc,
      inside: distance <= 0 && abs(x) < edge.half)
  }
}

/// Exact solution of a damped oscillator. Reversing the target preserves velocity.
struct SpringValue {
  var value: CGFloat = 0
  var velocity: CGFloat = 0

  mutating func step(to target: CGFloat, frequency: CGFloat, damping: CGFloat, dt: CGFloat) {
    let x = value - target
    let decay = damping * frequency
    let w = sqrt(frequency * frequency - decay * decay)
    let c = cos(w * dt)
    let s = sin(w * dt) / w
    let e = exp(-decay * dt)
    value = target + e * (x * c + (velocity + decay * x) * s)
    velocity = e * (velocity * c - (decay * velocity + frequency * frequency * x) * s)
    if abs(value - target) < 0.001 && abs(velocity) < 0.03 {
      value = target
      velocity = 0
    }
  }
}

struct NotchMotion {
  static let height: CGFloat = 48
  static let margin: CGFloat = 16
  static let headroom: CGFloat = 8
  static func bodyWidth(count: Int, cutout: CGFloat, screen: CGFloat) -> CGFloat {
    let row = count == 0 ? 244 : 88 + 36 * CGFloat(min(12, count))
    return min(screen - 2 * margin, max(cutout + 22, row))
  }

  private(set) var depth = SpringValue()
  private(set) var breadth = SpringValue()
  private(set) var pull = SpringValue()
  private(set) var tilt = SpringValue()
  var expanded = false
  var strength: CGFloat = 0
  var bias: CGFloat = 0

  mutating func approach(_ target: NotchTarget) {
    // Decay in place on exit. Do not sweep across the entire lip on first contact.
    if target.strength > 0 {
      bias = target.bias
      if hint < 0.01 { tilt = SpringValue(value: bias) }
    }
    strength = target.strength
  }
  var settled: Bool {
    let goal: CGFloat = expanded ? 1 : 0
    return depth.value == goal && breadth.value == goal && pull.value == strength
      && tilt.value == bias && [depth, breadth, pull, tilt].allSatisfy { $0.velocity == 0 }
  }

  mutating func step(_ dt: TimeInterval, reduced: Bool = false) {
    let goal: CGFloat = expanded ? 1 : 0
    if reduced {
      depth = SpringValue(value: goal)
      breadth = depth
      pull = SpringValue(value: strength)
      tilt = SpringValue(value: bias)
      return
    }
    depth.step(to: goal, frequency: expanded ? 25 : 30, damping: expanded ? 0.60 : 0.86, dt: dt)
    breadth.step(to: goal, frequency: expanded ? 31 : 25, damping: expanded ? 0.67 : 0.89, dt: dt)
    pull.step(to: strength, frequency: 46, damping: 0.69, dt: dt)
    tilt.step(to: bias, frequency: 40, damping: 0.77, dt: dt)
  }

  var progress: CGFloat { min(1, max(0, depth.value)) }
  var hint: CGFloat { min(1.06, max(0, pull.value)) * (1 - progress) }
  var edgeDepth: CGFloat { max(0, depth.value) * Self.height }
  var bulge: CGFloat { hint * 6 }
  var contentOpacity: CGFloat {
    let u = min(1, max(0, (progress - 0.35) / 0.58))
    return u * u * (3 - 2 * u)
  }
}
