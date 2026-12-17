import Foundation

public enum EventDestination: Hashable {
  case end
  case before(UUID)
  case after(UUID)
  case branch(UUID, Int)
}

extension Array where Element == SequenceDiagram.Event {
  mutating func editEvent(_ id: UUID, _ body: (inout [Element], Int) throws -> Void) rethrows
    -> Bool
  {
    for index in indices {
      if self[index].id == id {
        try body(&self, index)
        return true
      }
      if var branches = self[index].branches {
        for j in branches.indices where try branches[j].events.editEvent(id, body) {
          self[index].branches = branches
          return true
        }
      }
    }
    return false
  }

  mutating func insertEvents(_ items: [Element], at destination: EventDestination) throws {
    let bad = ProjectError("Invalid destination or recursive fragment")
    switch destination {
    case .end: append(contentsOf: items)
    case .before(let target), .after(let target):
      let found = editEvent(target) { events, index in
        events.insert(contentsOf: items, at: index + (destination == .before(target) ? 0 : 1))
      }
      if !found { throw bad }
    case .branch(let fragment, let branch):
      let found = try editEvent(fragment) { events, index in
        guard events[index].branches?.indices.contains(branch) == true else { throw bad }
        events[index].branches?[branch].events.append(contentsOf: items)
      }
      if !found { throw bad }
    }
  }
}

extension Project {
  public func movingEvent(_ id: UUID, in diagram: UUID, to destination: EventDestination) throws
    -> Project
  {
    try modifying(diagram) { view, _ in
      guard var seq = view.sequence else { throw ProjectError("Expected sequence") }
      var moving: [SequenceDiagram.Event] = []
      guard seq.events.editEvent(id, { events, index in moving.append(events.remove(at: index)) })
      else {
        throw ProjectError("Missing event")
      }
      try seq.events.insertEvents(moving, at: destination)
      view.sequence = seq
    }
  }

  package func updatingEvent(_ event: SequenceDiagram.Event, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, _ in
      guard
        view.sequence?.events.editEvent(event.id, { events, index in events[index] = event })
          == true
      else {
        throw ProjectError("Missing event")
      }
    }
  }

  public func removingRelation(_ id: UUID, in diagram: UUID, everywhere: Bool) throws -> Project {
    var copy = document
    for i in copy.diagrams.indices where everywhere || copy.diagrams[i].id == diagram {
      copy.diagrams[i].relations.removeAll { $0 == id }
      copy.diagrams[i].routes?.removeAll { $0.relationId == id }
    }
    if everywhere {
      copy.model.links?.removeAll { $0.id == id }
      copy.model.relations.removeAll { $0.id == id }
    }
    return try Project(document: copy, unknownField: unknownField)
  }
}

extension SequenceDiagram {
  package var orderedEvents: [Event] {
    func flatten(_ items: [Event]) -> [Event] {
      items.flatMap { event in [event] + (event.branches ?? []).flatMap { flatten($0.events) } }
    }
    return flatten(events)
  }
}
