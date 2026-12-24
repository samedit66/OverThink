import Foundation

extension ActivityKind {
  func size(_ name: String) -> CGSize {
    switch self {
    case .initial: CGSize(width: 18, height: 18)
    case .final: CGSize(width: 26, height: 26)
    case .decision, .merge: CGSize(width: 52, height: 42)
    case .fork, .join: CGSize(width: 164, height: 10)
    case .action: CGSize(width: max(132, measure(name, 15, true) + 40), height: 52)
    case .timeEvent: CGSize(width: max(42, measure(name, 15, true) + 16), height: 62)
    }
  }
}

extension Scene {
  // Process a whole frontier at once so parallel actions share a row.
  // When a loop blocks progress, resume at its first remaining node.
  private func activityRows(_ diagram: Diagram, _ project: Project) -> [[Node]] {
    var incoming = [UUID: Int]()
    var next = [UUID: [UUID]]()
    for id in diagram.relations {
      guard let flow = project.links[id] else { continue }
      incoming[flow.to, default: 0] += 1
      next[flow.from, default: []].append(flow.to)
    }
    var remaining = diagram.nodes
    var rows = [[Node]]()
    while let first = remaining.first {
      var row = remaining.filter { incoming[$0.elementId, default: 0] == 0 }
      if row.isEmpty { row = [first] }
      rows.append(row)
      let ids = Set(row.map(\.elementId))
      remaining.removeAll { ids.contains($0.elementId) }
      for node in row {
        for target in next[node.elementId] ?? [] { incoming[target, default: 0] -= 1 }
      }
    }
    return rows
  }

  mutating func activities(_ diagram: Diagram, _ project: Project) {
    for node in diagram.nodes {
      guard let item = project.subjects[node.elementId], let kind = item.activity else { continue }
      frames[item.id] = CGRect(
        origin: CGPoint(x: node.x ?? 0, y: node.y ?? 0), size: kind.size(item.name))
    }
    let lanes = diagram.containers ?? []
    var occupied = diagram.nodes.filter { $0.x != nil }.compactMap { frames[$0.elementId] }
    var y: Double = (lanes.map(\.y).min() ?? -30) + 54
    for row in activityRows(diagram, project) {
      for (owner, nodes) in Dictionary(grouping: row, by: \.container) {
        let lane = lanes.first { $0.id == owner }
        let center = lane?.rect.midX ?? ((lanes.map(\.rect.maxX).max() ?? -60) + 220)
        let width =
          nodes.compactMap { frames[$0.elementId]?.width }.reduce(0, +) + Double(nodes.count - 1)
          * 80
        var x = center - width / 2
        for node in nodes {
          guard var r = frames[node.elementId] else { continue }
          defer { x += r.width + 80 }
          if node.x == nil {
            r.origin = CGPoint(
              x: max(x, lane.map { $0.x + 24 } ?? x), y: max(y, lane.map { $0.y + 54 } ?? y))
            while let other = occupied.first(where: { $0.insetBy(dx: -24, dy: -36).intersects(r) })
            {
              r.origin.y = other.maxY + 68
            }
            occupied.append(r)
            frames[node.elementId] = r
          }
        }
      }
      for node in row { if let frame = frames[node.elementId] { y = max(y, Double(frame.maxY)) } }
      y += 76
    }
    for node in diagram.nodes {
      guard let item = project.subjects[node.elementId], let kind = item.activity,
        let r = frames[item.id]
      else { continue }
      let style = palette.readable(node.resolved(project))
      let stroke = style?.stroke ?? palette.foreground
      let fill = style?.fill ?? palette.fill
      let line = style?.lineWidth ?? 1.8
      let x = r.midX
      let y = r.midY
      switch kind {
      case .initial, .final:
        if kind == .final { shapes.append(.ellipse(r, palette.surface, stroke, line)) }
        shapes.append(.ellipse(kind == .final ? r.insetBy(dx: 5, dy: 5) : r, stroke, stroke, line))
      case .action:
        shapes.append(
          .box(r, fill: fill, stroke: style?.stroke ?? palette.accent, width: line, radius: 16))
        centered(item.name, x, y + 5, 15, true, style?.text)
      case .decision, .merge:
        let top = CGPoint(x: x, y: r.minY)
        shapes.append(
          .path(
            [
              top, CGPoint(x: r.maxX, y: y), CGPoint(x: x, y: r.maxY), CGPoint(x: r.minX, y: y),
              top,
            ], stroke: stroke, fill: fill, width: line))
      case .fork, .join:
        shapes.append(.box(r, fill: stroke, stroke: stroke, width: 1, radius: 1))
      case .timeEvent:
        let left = x - 16
        let top = r.minY
        let bottom = top + 36
        let a = CGPoint(x: left, y: top)
        shapes.append(
          .path(
            [
              a, CGPoint(x: left + 32, y: top), CGPoint(x: x, y: top + 18),
              CGPoint(x: left, y: bottom), CGPoint(x: left + 32, y: bottom),
              CGPoint(x: x, y: top + 18), a,
            ], stroke: stroke, fill: fill, width: line))
        centered(item.name, x, r.maxY - 5, 15, true, style?.text)
      }
    }
    subjectLinks(diagram, project)
  }
}
