import Foundation

extension Project {
  // PlantUML's activity syntax describes structured control flow, not an arbitrary graph.
  func plantUMLActivity(_ diagram: Diagram, escape: (String) -> String) -> [String]? {
    let nodes = Dictionary(uniqueKeysWithValues: diagram.nodes.map { ($0.elementId, $0) })
    let edges = diagram.relations.compactMap { links[$0] }
    let outgoing = Dictionary(grouping: edges, by: \.from)
    let routes = Dictionary(
      uniqueKeysWithValues: (diagram.routes ?? []).map { ($0.relationId, $0) })
    let lanes = Dictionary(
      uniqueKeysWithValues: (diagram.containers ?? []).map {
        ($0.id, escape($0.name).replacingOccurrences(of: "|", with: "¦"))
      })
    guard Set(lanes.values).count == lanes.count,
      lanes.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    else { return nil }
    let initial = diagram.nodes.filter { subjects[$0.elementId]?.activity == .initial }
    guard initial.count == 1, let start = initial.first else { return nil }
    var visited = Set<UUID>()
    var usedLanes = Set<UUID>()
    var lines: [String] = []
    var lane: UUID?
    if start.container == nil && !lanes.isEmpty { lines.append("| |") }

    func condition(_ edge: UseLink) -> String {
      let title = routes[edge.id]?.label?.title ?? ""
      let guardText = edge.condition.map { "[\($0)]" } ?? ""
      return escape([title, guardText].filter { !$0.isEmpty }.joined(separator: " "))
    }

    func enterLane(_ node: Node) {
      if lane == node.container { return }
      lane = node.container
      if let id = lane, let name = lanes[id] {
        usedLanes.insert(id)
        lines.append("|\(name)|")
      } else {
        lines.append("| |")
      }
    }

    func step(from edge: UseLink) -> UUID {
      let text = condition(edge)
      if !text.isEmpty { lines.append("-> \(text);") }
      return edge.to
    }

    func walk(_ first: UUID, until stop: ActivityKind? = nil, depth: Int = 0) -> UUID? {
      guard depth <= 64 else { return nil }
      var current = first
      while let node = nodes[current], let item = subjects[current], let kind = item.activity {
        if kind == stop { return current }
        guard visited.insert(current).inserted else { return nil }
        enterLane(node)
        let next = outgoing[current] ?? []
        switch kind {
        case .initial, .action:
          guard next.count == 1 else { return nil }
          if kind == .initial { lines.append("start") }
          if kind == .action { lines.append(":\(escape(item.name));") }
          current = step(from: next[0])
        case .final:
          guard stop == nil, next.isEmpty else { return nil }
          lines.append("stop")
          return current
        case .decision, .fork:
          let decision = kind == .decision
          guard decision ? next.count == 2 : next.count >= 2 else { return nil }
          var end: UUID?
          for (index, edge) in next.enumerated() {
            if decision {
              let label = condition(edge).replacingOccurrences(of: "(", with: "[")
                .replacingOccurrences(of: ")", with: "]")
              let question = escape(item.name).replacingOccurrences(of: "(", with: "[")
                .replacingOccurrences(of: ")", with: "]")
              lines.append(index == 0 ? "if (\(question)) then (\(label))" : "else (\(label))")
            } else {
              lines.append(index == 0 ? "fork" : "fork again")
            }
            enterLane(node)
            guard
              let branchEnd = walk(
                decision ? edge.to : step(from: edge),
                until: decision ? .merge : .join, depth: depth + 1), end == nil || end == branchEnd
            else { return nil }
            end = branchEnd
          }
          guard let end, let join = nodes[end], visited.insert(end).inserted,
            let continuation = outgoing[end], continuation.count == 1
          else { return nil }
          // PlantUML places the closing bar/diamond in the current partition.
          enterLane(join)
          lines.append(decision ? "endif" : "end fork")
          current = step(from: continuation[0])
        case .merge, .join, .timeEvent:
          return nil
        }
      }
      return nil
    }

    guard walk(start.elementId) != nil, visited.count == nodes.count, usedLanes.count == lanes.count
    else { return nil }
    return lines
  }
}
