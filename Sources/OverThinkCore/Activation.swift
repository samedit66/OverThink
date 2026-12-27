import Foundation

/// A visible execution interval, derived from the event stream. No separate IDs in the file.
package struct Activation {
  package let id, participant: UUID
  package let caller, parent: UUID?
  package var frame: CGRect
  package var end: SequenceDiagram.Event?
  package var insertion: EventDestination
  package var reply: UUID? { end?.kind == .reply && end?.to == caller ? end?.id : nil }
  package var adjustable: Bool { end == nil || end?.kind == .deactivate || reply != nil }
}

extension Preview {
  package func activation(at point: CGPoint, tolerance: CGFloat) -> Activation? {
    activations.last { $0.frame.contains(point) }
      ?? activations.last { $0.frame.insetBy(dx: -tolerance, dy: 0).contains(point) }
  }
}

extension Project {
  package func settingAutoReply(_ value: Bool, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, _ in view.sequence?.autoReply = value }
  }

  package func removingCallTree(_ id: UUID, in diagram: UUID, activations: [Activation]) throws
    -> Project
  {
    var ids: Set<UUID> = [id]
    for bar in activations where bar.id == id || bar.parent.map(ids.contains) == true {
      ids.insert(bar.id)
      if let end = bar.end, bar.adjustable { ids.insert(end.id) }
    }
    return try modifying(diagram) { view, _ in
      func remove(_ events: inout [SequenceDiagram.Event]) {
        events.removeAll { ids.contains($0.id) }
        for i in events.indices {
          if var branches = events[i].branches {
            for j in branches.indices { remove(&branches[j].events) }
            events[i].branches = branches
          }
        }
      }
      guard var seq = view.sequence else { throw ProjectError("Expected sequence") }
      remove(&seq.events)
      view.sequence = seq
    }
  }

  package func removingMessage(_ id: UUID, in diagram: UUID, activations: [Activation]) throws
    -> Project
  {
    if let bar = activations.first(where: { $0.reply == id }) {
      let end = SequenceDiagram.Event(
        id: id, kind: .deactivate, to: bar.participant, gap: bar.end?.gap)
      return try updatingEvent(end, in: diagram)
    }
    let bar = activations.first(where: { $0.id == id })
    return try modifying(diagram) { view, _ in
      guard var seq = view.sequence,
        seq.events.editEvent(id, { items, index in items.remove(at: index) })
      else { throw ProjectError("Missing sequence event") }
      if let end = bar?.end, end.kind == .deactivate {
        _ = seq.events.editEvent(end.id) { items, index in items.remove(at: index) }
      }
      view.sequence = seq
    }
  }

  /// Close a new call explicitly so later independent calls don't get absorbed into it.
  package func sequenceCall(
    from: UUID, to: UUID, in diagram: UUID, at destination: EventDestination
  )
    throws -> (Project, UUID)
  {
    let id = UUID()
    let project = try modifying(diagram) { view, _ in
      guard let seq = view.sequence else { throw ProjectError("Expected sequence") }
      var items = [SequenceDiagram.Event(id: id, kind: .synchronous, from: from, to: to)]
      if seq.autoReply == true {
        items.append(.init(id: UUID(), kind: .reply, from: to, to: from, text: "return", gap: 16))
      } else if seq.autoActivate == true {
        items.append(.init(id: UUID(), kind: .deactivate, to: to, gap: 16))
      }
      try view.sequence?.events.insertEvents(items, at: destination)
    }
    return (project, id)
  }

  package func answering(_ bar: Activation, in diagram: UUID) throws -> (Project, UUID) {
    guard let caller = bar.caller, bar.adjustable else { throw ProjectError("Missing caller") }
    if let reply = bar.reply { return (self, reply) }
    var event = bar.end ?? SequenceDiagram.Event(id: UUID(), kind: .reply)
    event.kind = .reply
    event.from = bar.participant
    event.to = caller
    return (try settingEnd(event, of: bar, in: diagram), event.id)
  }

  package func resizing(_ bar: Activation, by delta: CGFloat, in diagram: UUID) throws -> Project {
    guard bar.adjustable else { throw ProjectError("Invalid activation end") }
    var event = bar.end ?? SequenceDiagram.Event(id: UUID(), kind: .deactivate, to: bar.participant)
    event.gap = max(0, (event.gap ?? 0) + delta)
    return try settingEnd(event, of: bar, in: diagram)
  }

  private func settingEnd(_ event: SequenceDiagram.Event, of bar: Activation, in diagram: UUID)
    throws -> Project
  {
    if bar.end != nil { return try updatingEvent(event, in: diagram) }
    return try modifying(diagram) { view, _ in
      try view.sequence?.events.insertEvents([event], at: bar.insertion)
    }
  }
}
