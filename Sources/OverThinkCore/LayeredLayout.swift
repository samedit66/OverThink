import Foundation

private struct LayoutEdge {
  let a, b: UUID
  let inheritance: Bool
}

// Rank from the most connected root, then enforce superclass precedence.
// Cyclic inheritance is bounded and retains breadth-first ordering.
private func layers(_ ids: [UUID], edges: [LayoutEdge]) -> [[UUID]] {
  var neighbors = [UUID: [UUID]]()
  var parents = [UUID: [UUID]]()
  for edge in edges {
    neighbors[edge.a, default: []].append(edge.b)
    neighbors[edge.b, default: []].append(edge.a)
    if edge.inheritance { parents[edge.a, default: []].append(edge.b) }
  }
  var rank = [UUID: Int]()
  var order = [UUID]()
  let roots = ids.sorted {
    let a = parents[$0] == nil
    let b = parents[$1] == nil
    if a != b { return a }
    return (neighbors[$0]?.count ?? 0) > (neighbors[$1]?.count ?? 0)
  }
  for root in roots where rank[root] == nil {
    var i = order.count
    rank[root] = 0
    order.append(root)
    while i < order.count {
      let id = order[i]
      for next in neighbors[id] ?? [] where rank[next] == nil {
        rank[next] = (rank[id] ?? 0) + 1
        order.append(next)
      }
      i += 1
    }
  }
  let original = rank
  for pass in ids.indices {
    var changed = false
    for edge in edges where edge.inheritance {
      if let a = rank[edge.a], let b = rank[edge.b], a <= b {
        rank[edge.a] = b + 1
        changed = true
      }
    }
    if !changed { break }
    if pass == ids.count - 1 { rank = original }
  }
  var rows = Dictionary(grouping: order) { rank[$0] ?? 0 }.sorted { $0.key < $1.key }.map(\.value)
  // Alternate downward and upward barycenter sweeps. Stable ties use document order.
  for pass in 0..<6 {
    var positions = [UUID: Double]()
    for i in pass.isMultiple(of: 2) ? Array(rows.indices) : Array(rows.indices.reversed()) {
      var scores = [UUID: Double]()
      for (j, id) in rows[i].enumerated() {
        let adjacent = (neighbors[id] ?? []).compactMap { positions[$0] }
        scores[id] =
          adjacent.isEmpty
          ? (Double(j) + 0.5) / Double(rows[i].count)
          : adjacent.reduce(0, +) / Double(adjacent.count)
      }
      rows[i].sort { scores[$0, default: 0] < scores[$1, default: 0] }
      for (j, id) in rows[i].enumerated() {
        positions[id] = (Double(j) + 0.5) / Double(rows[i].count)
      }
    }
  }
  return rows
}

extension Project {
  func layered(_ diagram: Diagram, selection: Set<UUID>?) throws -> Diagram {
    var trial = diagram
    trial.relations = []
    if var boxes = trial.containers {
      for i in boxes.indices { boxes[i].collapsed = nil }
      trial.containers = boxes
    }
    var scene = Scene()
    _ = try scene.classes(trial, self)
    var frames = scene.frames
    var view = diagram
    let boxes = diagram.orderedContainers
    let fixed = diagram.nodes.filter { $0.x != nil || selection?.contains($0.elementId) == false }
    var locked = Set(fixed.compactMap(\.container))
    locked.formUnion(
      boxes.filter { $0.packageId == nil || selection != nil || $0.collapsed == true }.map(\.id))
    for box in boxes.reversed() where locked.contains(box.id) {
      if let parent = box.parentId { locked.insert(parent) }
    }
    var owner = [UUID: UUID]()
    for box in boxes {
      frames[box.id] = box.rect
      owner[box.id] = box.parentId
    }
    for node in diagram.nodes {
      owner[node.elementId] = node.container
      if node.x != nil || selection?.contains(node.elementId) == false {
        locked.insert(node.elementId)
      }
    }
    let edges = diagram.relations.compactMap { relations[$0] }
    let hidden = diagram.projection(self)
    for group in boxes.reversed().map(Optional.some) + [nil] {
      if let group, hidden[group.id] != nil { continue }
      let ids =
        diagram.nodes.filter { $0.container == group?.id }.map(\.elementId)
        + boxes.filter { $0.parentId == group?.id }.map(\.id)
      guard !ids.isEmpty else { continue }
      let available = Set(ids)
      func child(_ id: UUID) -> UUID? {
        var next: UUID? = id
        while let key = next {
          if available.contains(key) { return key }
          next = owner[key]
        }
        return nil
      }
      var links = [LayoutEdge]()
      for edge in edges {
        guard let a = child(edge.from), let b = child(edge.to), a != b else { continue }
        links.append(
          LayoutEdge(
            a: a, b: b, inheritance: edge.kind == .generalization || edge.kind == .realization))
      }
      if diagram.nesting == .linked {
        for id in ids {
          if let parent = classes[id]?.enclosingClassId, available.contains(parent) {
            links.append(LayoutEdge(a: id, b: parent, inheritance: true))
          }
        }
      }
      let rows = layers(
        ids.filter { frames[$0] != nil },
        edges: links.filter { frames[$0.a] != nil && frames[$0.b] != nil })
      let widths = rows.map { row in
        row.compactMap { frames[$0]?.width }.reduce(0, +) + CGFloat(row.count - 1) * 112
      }
      let total = widths.max() ?? 0
      let origin = group?.rect.origin ?? .zero
      let inset: CGFloat = group == nil ? 0 : 44
      var y = origin.y + (group == nil ? 0 : 72)
      var occupied = ids.filter { locked.contains($0) }.compactMap { frames[$0] }
      for (row, width) in zip(rows, widths) {
        var x = origin.x + inset + (total - width) / 2
        let height = row.compactMap { frames[$0]?.height }.max() ?? 0
        for id in row {
          guard var rect = frames[id] else { continue }
          defer { x += rect.width + 112 }
          if locked.contains(id) { continue }
          let old = rect.origin
          rect.origin = CGPoint(x: x, y: y + (height - rect.height) / 2)
          while let obstacle = occupied.first(where: {
            $0.insetBy(dx: -46, dy: -42).intersects(rect)
          }) {
            x = obstacle.maxX + 112
            rect.origin.x = x
          }
          if let box = boxes.first(where: { $0.id == id }) {
            let subtree = diagram.descendants(of: box.id)
            for key in Array(frames.keys) where owner[key].map(subtree.contains) == true {
              frames[key] = frames[key]?.offsetBy(dx: rect.minX - old.x, dy: rect.minY - old.y)
            }
          }
          frames[id] = rect
          occupied.append(rect)
        }
        y += height + 112
      }
      if let group {
        var r = group.rect
        if group.packageId != nil && !locked.contains(group.id) {
          r.size = CGSize(width: max(160, measure(group.name, 15, true) + 60), height: 80)
        }
        for frame in occupied { r = r.union(frame.insetBy(dx: -36, dy: -36)) }
        frames[group.id] = r
      }
    }
    for i in view.nodes.indices
    where !locked.contains(view.nodes[i].elementId) && hidden[view.nodes[i].elementId] == nil {
      let p = frames[view.nodes[i].elementId]?.origin
      view.nodes[i].x = p.map { Double($0.x) }
      view.nodes[i].y = p.map { Double($0.y) }
    }
    if var containers = view.containers {
      for i in containers.indices {
        guard let frame = frames[containers[i].id] else { continue }
        containers[i].x = frame.minX
        containers[i].y = frame.minY
        containers[i].width = frame.width
        containers[i].height = frame.height
      }
      view.containers = containers
    }
    return view
  }
}
