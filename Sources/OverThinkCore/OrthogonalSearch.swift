import Foundation

// A state includes the incoming axis so a turn costs more than continuing straight.
private struct Frontier {
  struct Entry {
    let state: Int
    let cost, estimate: CGFloat
  }
  var heap = [Entry]()
  mutating func push(_ value: Entry) {
    var i = heap.count
    heap.append(value)
    while i > 0 && heap[(i - 1) / 2].estimate > value.estimate {
      heap[i] = heap[(i - 1) / 2]
      i = (i - 1) / 2
    }
    heap[i] = value
  }
  mutating func pop() -> Entry? {
    guard let first = heap.first else { return nil }
    let last = heap.removeLast()
    if heap.isEmpty { return first }
    var i = 0
    while i * 2 + 1 < heap.count {
      var j = i * 2 + 1
      if j + 1 < heap.count && heap[j + 1].estimate < heap[j].estimate { j += 1 }
      if heap[j].estimate >= last.estimate { break }
      heap[i] = heap[j]
      i = j
    }
    heap[i] = last
    return first
  }
}

struct OrthogonalSearch {
  let obstacles: [CGRect]
  let existing: [CGRect]
  let labels: [CGRect]

  func path(
    from a: CGRect, to b: CGRect, limit: CGFloat, source: Anchor? = nil, target: Anchor? = nil
  ) -> [CGPoint]? {
    func ports(_ r: CGRect) -> [CGPoint] {
      [
        CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.minY),
        CGPoint(x: r.midX, y: r.maxY),
      ]
    }
    let starts = source.map { [$0.point(in: a)] } ?? ports(a)
    let goals = target.map { [$0.point(in: b)] } ?? ports(b)
    // Prefer the closest side for a fixed origin, while allowing a detour around obstacles.
    let preferred = source.flatMap { anchor in
      let origin = anchor.point(in: a)
      return goals.min { origin.distance($0) < origin.distance($1) }
    }
    func axis(_ anchor: Anchor?, _ index: Int) -> Int {
      guard let anchor else { return index / 2 }
      return anchor.side == .top || anchor.side == .bottom ? 1 : 0
    }
    let xs = Set((starts + goals).map(\.x) + obstacles.flatMap { [$0.minX - 24, $0.maxX + 24] })
      .sorted()
    let ys = Set((starts + goals).map(\.y) + obstacles.flatMap { [$0.minY - 24, $0.maxY + 24] })
      .sorted()
    let width = xs.count
    guard width * ys.count <= 60000 else { return nil }
    let blocked = obstacles.map { rect in
      // Ports lie on the endpoint borders. Leave clearance around other classes.
      if (source != nil || target != nil) && rect != a && rect != b {
        return rect.insetBy(dx: -8, dy: -8)
      }
      return rect.insetBy(dx: 0.5, dy: 0.5)
    }
    func point(_ state: Int) -> CGPoint {
      CGPoint(x: xs[state / 2 % width], y: ys[state / 2 / width])
    }
    func estimate(_ p: CGPoint) -> CGFloat {
      max(0, b.minX - p.x, p.x - b.maxX) + max(0, b.minY - p.y, p.y - b.maxY)
    }
    var frontier = Frontier()
    var costs = [Int: CGFloat]()
    var previous = [Int: Int]()
    for (i, p) in starts.enumerated() {
      guard let x = xs.firstIndex(of: p.x), let y = ys.firstIndex(of: p.y) else { continue }
      let state = 2 * (y * width + x) + axis(source, i)
      costs[state] = 0
      frontier.push(.init(state: state, cost: 0, estimate: estimate(p)))
    }
    while let entry = frontier.pop() {
      if entry.estimate >= limit { break }
      let state = entry.state
      guard costs[state] == entry.cost else { continue }
      let p = point(state)
      if let i = goals.firstIndex(of: p), axis(target, i) == state % 2 {
        var path = [p]
        var cursor = state
        while let prior = previous[cursor] {
          if prior % 2 != cursor % 2 { path.append(point(prior)) }
          cursor = prior
        }
        path.append(point(cursor))
        return path.reversed()
      }
      let x = state / 2 % width
      let y = state / 2 / width
      for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        guard xs.indices.contains(x + dx), ys.indices.contains(y + dy) else { continue }
        let axis = dx == 0 ? 1 : 0
        if entry.cost == 0 && state % 2 != axis { continue }
        let next = 2 * ((y + dy) * width + x + dx) + axis
        let q = point(next)
        var cost = entry.cost + p.distance(q) + (state % 2 == axis ? 0 : 42)
        if let preferred, q != preferred, goals.contains(q) { cost += 96 }
        if cost >= costs[next, default: .infinity] { continue }
        let segment = CGRect(
          x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y)
        ).insetBy(dx: -0.25, dy: -0.25)
        if blocked.contains(where: segment.intersects) { continue }
        if labels.contains(where: segment.intersects) { cost += 3000 }
        for line in existing where line.intersects(segment) {
          let parallel = (line.width > line.height) == (axis == 0)
          if parallel {
            let shared = line.intersection(segment)
            if max(shared.width, shared.height) > 3 { cost += 450 }
          } else {
            let through =
              axis == 0
              ? p.y > line.minY + 1 && p.y < line.maxY - 1
              : p.x > line.minX + 1 && p.x < line.maxX - 1
            if through { cost += 2400 }
          }
        }
        if cost >= costs[next, default: .infinity] { continue }
        costs[next] = cost
        previous[next] = state
        frontier.push(.init(state: next, cost: cost, estimate: cost + estimate(q)))
      }
    }
    return nil
  }
}
