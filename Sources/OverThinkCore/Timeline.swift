import Foundation

public struct TimelineEntry: Identifiable {
  public let id: UUID
  public let kind: String
  public let detail: String
  public var title: String { kind + " " + detail }
  public let depth: Int
  public let isFragment: Bool
  public let gap: Double
}

extension Project {
  public func timeline(in diagram: Diagram) -> [TimelineEntry] {
    var rows = [TimelineEntry]()
    func append(_ events: [SequenceDiagram.Event], _ depth: Int) {
      for event in events {
        let detail =
          event.branches?.map { $0.condition ?? "…" }.joined(separator: " / ") ?? message(event)
        rows.append(
          .init(
            id: event.id, kind: event.kind.rawValue, detail: detail, depth: depth,
            isFragment: event.branches != nil, gap: event.gap ?? 0))
        for branch in event.branches ?? [] { append(branch.events, depth + 1) }
      }
    }
    append(diagram.sequence?.events ?? [], 0)
    return rows
  }

  public enum TimelineEdit {
    case move(Int)
    case toggle, remove
    case gap(Double)
    case wrap(String, String)
    case unwrap
  }

  public func changingEvent(_ id: UUID, in diagram: UUID, _ edit: TimelineEdit) throws -> Project {
    func change(_ events: inout [SequenceDiagram.Event]) throws -> Bool {
      for i in events.indices {
        if events[i].id == id {
          switch edit {
          case .move(let delta):
            guard abs(Double(delta)) == 1, events.indices.contains(i + delta) else {
              throw ProjectError("Reached branch boundary")
            }
            events.swapAt(i, i + delta)
          case .toggle: events[i].collapsed = events[i].collapsed != true
          case .remove: events.remove(at: i)
          case .gap(let gap): events[i].gap = gap
          case .unwrap:
            guard let branches = events[i].branches else { throw ProjectError("Select a fragment") }
            events.replaceSubrange(i...i, with: branches.flatMap(\.events))
          case .wrap(let raw, let guardText):
            guard let kind = SequenceDiagram.Event.Kind(rawValue: raw),
              [.loop, .opt, .alt, .par].contains(kind)
            else { throw ProjectError("Unknown fragment") }
            var branches = [SequenceDiagram.Branch(condition: guardText, events: [events[i]])]
            if kind == .alt || kind == .par {
              let next = events.indices.contains(i + 1) ? [events.remove(at: i + 1)] : []
              branches.append(.init(condition: kind == .alt ? "else" : "parallel", events: next))
            }
            events[i] = .init(
              id: UUID(), kind: kind, from: nil, to: nil, operationId: nil, text: nil,
              branches: branches, gap: nil, collapsed: false, style: nil)
          }
          return true
        }
        if var branches = events[i].branches {
          for j in branches.indices {
            if try change(&branches[j].events) {
              events[i].branches = branches
              return true
            }
          }
        }
      }
      return false
    }
    return try modifying(diagram) { view, _ in
      guard var sequence = view.sequence, try change(&sequence.events) else {
        throw ProjectError("Missing sequence event")
      }
      view.sequence = sequence
    }
  }

  public func addingNote(
    _ text: String, in diagram: UUID, at point: CGPoint? = nil, anchor: UUID? = nil
  ) throws -> Project {
    let id = UUID()
    let draft = try modifying(diagram) { view, _ in
      var notes = view.notes ?? []
      notes.append(Note(anchorId: anchor, id: id, text: text, style: nil))
      view.notes = notes
    }
    if let point { return try draft.positioned(id, in: diagram, at: point) }
    let preview = try Preview(project: draft, diagram: draft.select(diagram.uuidString))
    guard let origin = preview.noteFrames[id]?.origin else { throw ProjectError("Invalid frame") }
    return try draft.positioned(id, in: diagram, at: origin)
  }

  public func togglingSection(_ element: UUID, in diagram: UUID, operations: Bool) throws -> Project
  {
    try modifying(diagram) { view, _ in
      guard let i = view.nodes.firstIndex(where: { $0.elementId == element }) else {
        throw ProjectError("Missing node")
      }
      if operations {
        view.nodes[i].hideOperations = view.nodes[i].hideOperations != true
      } else {
        view.nodes[i].hideAttributes = view.nodes[i].hideAttributes != true
      }
    }
  }

  public func duplicated(_ element: UUID, in diagram: UUID, at point: CGPoint? = nil) throws
    -> Project
  {
    let source = try select(diagram.uuidString)
    guard let name = elements(in: source).first(where: { $0.id == element })?.name else {
      throw ProjectError("Missing selection")
    }
    var title = name + " Copy"
    var index = 2
    let used = Set(document.model.classes.map(\.name) + elements(in: source).map(\.name))
    while used.contains(title) {
      title = name + " Copy \(index)"
      index += 1
    }
    if let item = subjects[element] {
      return try adding(
        title, kind: item.activity?.rawValue ?? (item.actor ? "actor" : "useCase"), in: diagram,
        at: point)
    }
    if let p = source.sequence?.participants.first(where: { $0.id == element }) {
      return try adding(title, kind: p.kind.rawValue, in: diagram, at: point)
    }
    guard let item = classes[element] else { throw ProjectError("Missing class") }
    return try modifying(diagram) { view, model in
      let id = UUID()
      let members = item.members?.map { m in
        let params = m.parameters?.map {
          Parameter(id: UUID(), name: $0.name, type: $0.type, defaultValue: $0.defaultValue)
        }
        return Member(
          id: UUID(), name: m.name, kind: m.kind, visibility: m.visibility, isStatic: m.isStatic,
          isAbstract: m.isAbstract, type: m.type, defaultValue: m.defaultValue, parameters: params,
          source: m.source)
      }
      model.classes.append(
        .init(
          id: id, name: title, kind: item.kind, package: item.package,
          stereotypes: item.stereotypes, members: members, source: item.source))
      view.nodes.append(
        .init(
          elementId: id, x: point.map { Double($0.x) }, y: point.map { Double($0.y) }, width: nil,
          height: nil, pinned: nil, hideAttributes: nil,
          hideOperations: nil, hiddenMembers: nil,
          style: view.nodes.first { $0.elementId == element }?.style))
    }
  }
}

extension Diagram {
  package func noteText(_ id: UUID) -> String? {
    if let note = notes?.first(where: { $0.id == id }) { return note.text }
    guard let event = sequence?.orderedEvents.first(where: { $0.id == id && $0.kind == .note })
    else { return nil }
    return event.text ?? ""
  }
}

extension Project {
  package func editingNote(_ id: UUID, in diagram: UUID, text: String) throws -> Project {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ProjectError("Empty note")
    }
    return try modifying(diagram) { view, _ in
      if let index = view.notes?.firstIndex(where: { $0.id == id }) {
        view.notes?[index].text = text
      } else if view.sequence?.orderedEvents.contains(where: { $0.id == id && $0.kind == .note })
        == true
      {
        _ = try view.sequence?.events.editEvent(id) { events, index in events[index].text = text }
      } else {
        throw ProjectError("Unknown note")
      }
    }
  }
}

extension Project {
  package func anchoringNote(_ id: UUID, in diagram: UUID, to target: UUID?, preview: Preview)
    throws -> Project
  {
    try modifying(diagram) { view, _ in
      guard let i = view.notes?.firstIndex(where: { $0.id == id }), let note = view.notes?[i] else {
        throw ProjectError("Unknown note")
      }
      view.notes?[i] = preview.reanchoring(note, to: target)
    }
  }
}
