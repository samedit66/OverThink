import Foundation

extension Project {
  /// Apply a structural edit and its layout as one undoable change.
  package func arrangingChanges(from previous: Project, in id: UUID, mode: LayoutMode) throws
    -> Project
  {
    guard let old = previous.diagrams.first(where: { $0.id == id }),
      let new = diagrams.first(where: { $0.id == id })
    else { return self }
    let oldIDs = old.sequence?.participants.map(\.id) ?? old.nodes.map(\.elementId)
    let newIDs = new.sequence?.participants.map(\.id) ?? new.nodes.map(\.elementId)
    let changed =
      oldIDs != newIDs
      || old.sequence?.orderedEvents.map(\.id) != new.sequence?.orderedEvents.map(\.id)
    if mode == .automatic {
      guard changed || old.relations != new.relations else { return self }
      return try laidOut(id.uuidString, mode: mode)
    }
    guard changed else { return self }
    // Older documents can have visible elements without stored coordinates.
    guard
      new.nodes.contains(where: { $0.x == nil })
        || new.sequence?.participants.contains(where: { $0.x == nil }) == true
    else { return self }
    let frames = try Preview(project: previous, diagram: old).frames
    let preserved = try modifying(id) { view, _ in
      for i in view.nodes.indices where view.nodes[i].x == nil {
        if let origin = frames[view.nodes[i].elementId]?.origin {
          view.nodes[i].x = origin.x
          view.nodes[i].y = origin.y
        }
      }
      if var sequence = view.sequence {
        for i in sequence.participants.indices where sequence.participants[i].x == nil {
          sequence.participants[i].x = frames[sequence.participants[i].id].map { Double($0.minX) }
        }
        view.sequence = sequence
      }
    }
    return try preserved.laidOut(id.uuidString, mode: mode)
  }

  /// Keep connected classes together in the temporary layout, without reordering the document.
  func connectedOrder(_ diagram: Diagram) -> [Node] {
    var neighbors: [UUID: [UUID]] = [:]
    for id in diagram.relations {
      guard let edge = relations[id] else { continue }
      neighbors[edge.from, default: []].append(edge.to)
      neighbors[edge.to, default: []].append(edge.from)
    }
    var remaining = Dictionary(uniqueKeysWithValues: diagram.nodes.map { ($0.elementId, $0) })
    var result: [Node] = []
    var cursor = 0
    for node in diagram.nodes {
      guard remaining.removeValue(forKey: node.elementId) != nil else { continue }
      result.append(node)
      while cursor < result.count {
        for id in neighbors[result[cursor].elementId] ?? [] {
          if let next = remaining.removeValue(forKey: id) { result.append(next) }
        }
        cursor += 1
      }
    }
    return result
  }
}
