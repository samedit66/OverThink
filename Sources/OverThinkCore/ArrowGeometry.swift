import Foundation

extension CGPoint {
  func distance(_ b: CGPoint) -> Double { hypot(x - b.x, y - b.y) }
  func blend(_ b: CGPoint, _ t: Double) -> CGPoint {
    CGPoint(x: x + (b.x - x) * t, y: y + (b.y - y) * t)
  }
}

extension Anchor {
  package func point(in r: CGRect, ellipse: Bool = false) -> CGPoint {
    let k = fraction ?? 0.5
    let x = r.minX + k * r.width
    let y = r.minY + k * r.height
    let p: CGPoint
    switch side {
    case .top: p = CGPoint(x: x, y: r.minY)
    case .bottom: p = CGPoint(x: x, y: r.maxY)
    case .left: p = CGPoint(x: r.minX, y: y)
    case .right: p = CGPoint(x: r.maxX, y: y)
    }
    return ellipse ? Self.port(r, p, true) : p
  }
  static func port(_ r: CGRect, _ toward: CGPoint, _ ellipse: Bool, diamond: Bool = false)
    -> CGPoint
  {
    let dx = toward.x - r.midX
    let dy = toward.y - r.midY
    let u = abs(dx) / r.width
    let v = abs(dy) / r.height
    let d = 2 * max(0.00001, diamond ? u + v : ellipse ? hypot(u, v) : max(u, v))
    return CGPoint(x: r.midX + dx / d, y: r.midY + dy / d)
  }
  package static func nearest(_ p: CGPoint, in r: CGRect) -> Anchor {
    let dx = (p.x - r.midX) / r.width
    let dy = (p.y - r.midY) / r.height
    if abs(dx) > abs(dy) {
      return Anchor(dx < 0 ? .left : .right, max(0, min(1, 0.5 + dy / (2 * abs(dx)))))
    }
    return Anchor(dy < 0 ? .top : .bottom, max(0, min(1, 0.5 + dx / max(0.001, 2 * abs(dy)))))
  }
}

struct ArrowGeometry {
  let vertices: [CGPoint]
  let path: [CGPoint]
  init(
    _ a: CGRect, _ b: CGRect, route: Route?, style: Style?, fallback: [CGPoint],
    useCase: Bool = false, ellipses: (Bool, Bool) = (false, false),
    diamonds: (Bool, Bool) = (false, false), lane: Int = 0,
    obstacles: [CGRect] = []
  ) {
    let mode = route?.routing ?? style?.arrow?.routing ?? .auto
    let bend = mode == .straight ? [] : route?.points.map { CGPoint(x: $0.x, y: $0.y) } ?? []
    var points = fallback
    let middleA = CGPoint(x: a.midX, y: a.midY)
    let middleB = CGPoint(x: b.midX, y: b.midY)
    var endA =
      route?.source?.point(in: a, ellipse: ellipses.0)
      ?? Anchor.port(a, bend.first ?? middleB, ellipses.0)
    var endB =
      route?.target?.point(in: b, ellipse: ellipses.1)
      ?? Anchor.port(b, bend.last ?? middleA, ellipses.1)
    if lane > 0 && bend.isEmpty && a != b {
      let shift = Double((lane + 1) / 2) * (lane % 2 == 1 ? 18.0 : -18.0)
      let horizontal = abs(a.midX - b.midX) > abs(a.midY - b.midY)
      func shifted(_ r: CGRect, _ p: CGPoint, _ ellipse: Bool) -> CGPoint {
        var dest = p
        if horizontal { dest.y += shift } else { dest.x += shift }
        return Anchor.port(r, dest, ellipse)
      }
      if route?.source == nil { endA = shifted(a, endA, ellipses.0) }
      if route?.target == nil { endB = shifted(b, endB, ellipses.1) }
    }
    if diamonds.0 { endA = Anchor.port(a, endA, false, diamond: true) }
    if diamonds.1 { endB = Anchor.port(b, endB, false, diamond: true) }
    let direct = mode == .straight || mode == .polyline || (useCase && mode == .auto)
    let custom = route?.source != nil || route?.target != nil
    if a == b && bend.isEmpty && !fallback.isEmpty {
      if let source = route?.source { points[0] = source.point(in: a) }
      if let target = route?.target { points[points.count - 1] = target.point(in: b) }
    } else if mode == .bezier {
      let horizontal = abs(endA.x - endB.x) >= abs(endA.y - endB.y)
      let mid = endA.blend(endB, 0.5)
      let archX = abs(endA.x - endB.x) < 1 ? min(70, abs(endA.y - endB.y) * 0.3) : 0
      let archY = abs(endA.y - endB.y) < 1 ? min(70, abs(endA.x - endB.x) * 0.3) : 0
      let c =
        bend.first
        ?? (horizontal
          ? CGPoint(x: mid.x, y: endA.y - archY) : CGPoint(x: endA.x + archX, y: mid.y))
      let d =
        bend.count > 1
        ? bend[1]
        : (horizontal ? CGPoint(x: mid.x, y: endB.y - archY) : CGPoint(x: endB.x + archX, y: mid.y))
      points = [endA, c, d, endB]
      vertices = points
      path = (0...48).map { i in
        let t = Double(i) / 48
        let ab = endA.blend(c, t)
        let bc = c.blend(d, t)
        let cd = d.blend(endB, t)
        return ab.blend(bc, t).blend(bc.blend(cd, t), t)
      }
      return
    } else if direct {
      points = [endA] + (mode == .straight ? [] : bend) + [endB]
    } else if custom, bend.isEmpty, !useCase, !obstacles.isEmpty,
      let path = OrthogonalSearch(obstacles: obstacles, existing: [], labels: [])
        .path(from: a, to: b, limit: .infinity, source: route?.source, target: route?.target)
    {
      points = path
    } else if custom, !useCase, bend.isEmpty, !fallback.isEmpty {
      points = fallback
    } else if custom || useCase || (lane > 0 && mode != .auto) {
      points = [endA]
      var cursor = endA
      for p in bend + [endB] {
        if cursor.x != p.x && cursor.y != p.y {
          if bend.isEmpty {
            let x = (cursor.x + p.x) / 2
            points += [CGPoint(x: x, y: cursor.y), CGPoint(x: x, y: p.y)]
          } else {
            points.append(CGPoint(x: p.x, y: cursor.y))
          }
        }
        points.append(p)
        cursor = p
      }
    }
    var clean = [CGPoint]()
    for p in points where p != clean.last { clean.append(p) }
    if clean.count < 2 { clean = points }
    while clean.count > 2 && clean[0].distance(clean[1]) < 0.0001 { clean.removeFirst() }
    if bend.isEmpty && !custom && clean.count > 2
      && (clean.allSatisfy { $0.x == clean[0].x } || clean.allSatisfy { $0.y == clean[0].y })
    {
      clean = [clean[0], clean[clean.count - 1]]
    }
    vertices = clean
    let round = mode == .rounded || (mode == .auto && !useCase && bend.isEmpty)
    path = round ? Self.rounded(clean, style?.arrow?.radius ?? 7) : clean
  }

  static func rounded(_ points: [CGPoint], _ radius: Double) -> [CGPoint] {
    guard points.count > 2, radius > 0 else { return points }
    var result = [points[0]]
    for i in 1..<(points.count - 1) {
      let a = points[i - 1]
      let b = points[i]
      let c = points[i + 1]
      let r = min(radius, b.distance(a) / 2, b.distance(c) / 2)
      if r == 0 { continue }
      let p = b.blend(a, r / b.distance(a))
      let q = b.blend(c, r / b.distance(c))
      if (p.x == q.x && b.x == p.x) || (p.y == q.y && b.y == p.y) {
        result.append(b)
        continue
      }
      for j in 0...10 {
        let t = Double(j) / 10
        result.append(p.blend(b, t).blend(b.blend(q, t), t))
      }
    }
    result.append(points[points.count - 1])
    return result
  }
}

extension Scene {
  mutating func lane(_ a: UUID, _ b: UUID) -> Int {
    let pair: Set<UUID> = [a, b]
    let n = lanes[pair, default: 0]
    lanes[pair] = n + 1
    return n
  }
  func crossingPaths(_ points: [CGPoint], _ mode: Crossings) -> [[CGPoint]] {
    guard mode != .normal, let first = points.first else { return [points] }
    var parts = [[CGPoint]]()
    var part = [first]
    for (a, b) in zip(points, points.dropFirst()) {
      let len = a.distance(b)
      if len > 16 {
        let dx = b.x - a.x
        let dy = b.y - a.y
        var hits = [Double]()
        for path in arrowPaths.values {
          for (p, q) in zip(path, path.dropFirst()) {
            let x = q.x - p.x
            let y = q.y - p.y
            let det = dx * y - dy * x
            guard abs(det) > 0.001 else { continue }
            let t = ((p.x - a.x) * y - (p.y - a.y) * x) / det
            let u = ((p.x - a.x) * dy - (p.y - a.y) * dx) / det
            if t * len > 7 && (1 - t) * len > 7 && u >= 0 && u <= 1 { hits.append(t) }
          }
        }
        var previous = -20.0
        for t in hits.sorted() where t * len - previous > 14 {
          previous = t * len
          part.append(a.blend(b, t - 6 / len))
          if mode == .gap {
            parts.append(part)
            part = []
          } else {
            for j in 1..<12 {
              let angle = Double(j) * Double.pi / 12
              let p = a.blend(b, t - 6 * cos(angle) / len)
              part.append(
                CGPoint(x: p.x + 6 * sin(angle) * dy / len, y: p.y - 6 * sin(angle) * dx / len))
            }
          }
          part.append(a.blend(b, t + 6 / len))
        }
      }
      part.append(b)
    }
    parts.append(part)
    return parts
  }
}

extension Routing {
  package var sample: [CGPoint] {
    let a = CGRect(x: -2, y: 1, width: 4, height: 4)
    let b = CGRect(x: 32, y: 15, width: 4, height: 4)
    var route = Route.empty(UUID())
    route.routing = self
    if self == .polyline { route.points = [.init(x: 11, y: 17), .init(x: 21, y: 3)] }
    return ArrowGeometry(
      a, b, route: route, style: nil,
      fallback: [
        CGPoint(x: 2, y: 3), CGPoint(x: 17, y: 3), CGPoint(x: 17, y: 17), CGPoint(x: 32, y: 17),
      ]
    ).path
  }
}
