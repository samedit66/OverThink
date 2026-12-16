import Foundation

extension Project {
  public static func empty(named name: String = "Untitled") throws -> Project {
    try Project(
      document: Document(
        version: Document.currentVersion, id: UUID(), name: name,
        model: Model(classes: [], relations: []), diagrams: [], styles: nil))
  }

  public func addingDiagram(_ name: String, kind: Diagram.Kind) throws -> Project {
    var copy = document
    let sequence =
      kind == .sequence
      ? SequenceDiagram(
        participants: [], events: [], autoActivate: true, autoReply: false, numbered: true) : nil
    copy.diagrams.append(
      Diagram(
        id: UUID(), name: name, type: kind, nodes: [], relations: [], routes: nil, notes: nil,
        sequence: sequence))
    return try Project(document: copy, unknownField: unknownField)
  }

  func modifying(_ diagram: UUID, _ body: (inout Diagram, inout Model) throws -> Void) throws
    -> Project
  {
    var copy = document
    guard let i = copy.diagrams.firstIndex(where: { $0.id == diagram }) else {
      throw ProjectError("Unknown diagram")
    }
    try body(&copy.diagrams[i], &copy.model)
    return try Project(document: copy, unknownField: unknownField)
  }

  public func elements(in diagram: Diagram) -> [(id: UUID, name: String)] {
    if let sequence = diagram.sequence {
      return sequence.participants.map { ($0.id, participantName($0)) }
    }
    return diagram.nodes.compactMap { node in classes[node.elementId].map { ($0.id, $0.name) } }
  }

  public func adding(_ name: String, kind: String, in diagram: UUID, at point: CGPoint? = nil)
    throws -> Project
  {
    try modifying(diagram) { view, model in
      if view.type == .sequence {
        guard let kind = SequenceDiagram.Participant.Kind(rawValue: kind) else {
          throw ProjectError("Invalid participant kind")
        }
        let linked = model.classes.filter { $0.name == name }
        let classId = linked.count == 1 && kind == .participant ? linked.first?.id : nil
        view.sequence?.participants.append(
          .init(
            id: UUID(), kind: kind, name: classId == nil ? name : nil, classId: classId,
            x: point.map { Double($0.x) }, style: nil))
      } else {
        guard let kind = Classifier.Kind(rawValue: kind) else {
          throw ProjectError("Invalid class kind")
        }
        let matches = model.classes.filter { $0.name == name }
        guard matches.count < 2 else { throw ProjectError("Ambiguous class name") }
        let id = matches.first?.id ?? UUID()
        if matches.isEmpty {
          model.classes.append(
            Classifier(
              id: id, name: name, kind: kind, package: nil, stereotypes: nil, members: nil,
              source: nil))
        }
        view.nodes.append(
          Node(
            elementId: id, x: point.map { Double($0.x) }, y: point.map { Double($0.y) }, width: nil,
            height: nil, pinned: nil, hideAttributes: nil, hideOperations: nil, hiddenMembers: nil,
            style: nil))
      }
    }
  }

  public func positioned(
    _ element: UUID, in diagram: UUID, at position: CGPoint, pinned: Bool = true
  ) throws -> Project {
    try modifying(diagram) { view, _ in
      if let i = view.notes?.firstIndex(where: { $0.id == element }) {
        let anchor = view.notes?[i].anchorId
        let origin =
          try anchor.flatMap { try Preview(project: self, diagram: view).frames[$0]?.origin }
          ?? .zero
        view.notes?[i].x = position.x - origin.x
        view.notes?[i].y = position.y - origin.y
      } else if let i = view.nodes.firstIndex(where: { $0.elementId == element }) {
        view.nodes[i].x = position.x
        view.nodes[i].y = position.y
        view.nodes[i].pinned = pinned
      } else if let i = view.sequence?.participants.firstIndex(where: { $0.id == element }) {
        view.sequence?.participants[i].x = position.x
      } else {
        throw ProjectError("Unknown element")
      }
    }
  }

  public func connecting(
    _ from: UUID, _ to: UUID, kind: String, label: String, in diagram: UUID,
    destination: EventDestination = .end, operation: UUID? = nil
  )
    throws -> Project
  {
    try modifying(diagram) { view, model in
      if view.type == .sequence {
        guard let kind = SequenceDiagram.Event.Kind(rawValue: kind) else {
          throw ProjectError("Invalid message kind")
        }
        let unary = [.activate, .deactivate, .note].contains(kind)
        let receiver = kind == .self ? from : to
        var items = [
          SequenceDiagram.Event(
            id: UUID(), kind: kind, from: unary ? nil : from, to: receiver, operationId: operation,
            text: label.isEmpty ? nil : label, branches: nil, gap: nil, collapsed: nil, style: nil)
        ]
        if view.sequence?.autoReply == true && kind == .synchronous {
          items.append(
            .init(
              id: UUID(), kind: .reply, from: to, to: from, operationId: nil, text: "return",
              branches: nil, gap: nil, collapsed: nil, style: nil))
        }
        try view.sequence?.events.insertEvents(items, at: destination)
      } else {
        guard let kind = Relation.Kind(rawValue: kind) else {
          throw ProjectError("Invalid relation kind")
        }
        let existing = model.relations.first { $0.kind == kind && $0.from == from && $0.to == to }
        let edge =
          existing ?? Relation(id: UUID(), kind: kind, from: from, to: to, fromEnd: nil, toEnd: nil)
        if existing == nil { model.relations.append(edge) }
        view.relations.append(edge.id)
      }
    }
  }

  public func removingView(_ element: UUID, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, model in
      try detachNotes(from: element, in: &view)
      if view.type == .sequence {
        if view.sequence?.orderedEvents.contains(where: { $0.from == element || $0.to == element })
          == true
        {
          throw ProjectError("Remove or reassign events that reference this participant first.")
        }
        view.sequence?.participants.removeAll { $0.id == element }
      } else {
        view.nodes.removeAll { $0.elementId == element }
        let ids = Set(model.relations.filter { $0.from == element || $0.to == element }.map(\.id))
        view.relations.removeAll { ids.contains($0) }
        view.routes?.removeAll { ids.contains($0.relationId) }
      }
    }
  }

  public func addingMembers(_ lines: String, to element: UUID) throws -> Project {
    var copy = document
    guard let i = copy.model.classes.firstIndex(where: { $0.id == element }) else {
      throw ProjectError("Unknown class")
    }
    var members = copy.model.classes[i].members ?? []
    for (index, line) in lines.components(separatedBy: .newlines).enumerated() {
      let text = line.trimmingCharacters(in: .whitespaces)
      if text.isEmpty { continue }
      do { members.append(try Member.parse(text)) } catch {
        throw ProjectError("Invalid signature on line \(index+1): \(text)")
      }
    }
    copy.model.classes[i].members = members
    return try Project(document: copy, unknownField: unknownField)
  }
}

extension Member {
  static func parse(_ line: String) throws -> Member {
    let bad = ProjectError("Invalid signature")
    func split(_ input: String, _ separator: Character) -> [String] {
      var parts = [""]
      var depth = 0
      for c in input {
        if "<([{".contains(c) { depth += 1 }
        if ">)]}".contains(c) { depth -= 1 }
        if c == separator && depth == 0 {
          parts.append("")
        } else {
          parts[parts.count - 1].append(c)
        }
      }
      return parts.map { $0.trimmingCharacters(in: .whitespaces) }
    }
    func value(_ s: String) throws -> Parameter {
      let assignment = split(s, "=")
      let fields = split(assignment[0], ":")
      guard fields.count <= 2, assignment.count <= 2, !fields.contains(""), !assignment.contains("")
      else { throw bad }
      return Parameter(
        id: UUID(), name: fields[0],
        type: fields.count == 2 ? ValueType(text: fields[1], classId: nil) : nil,
        defaultValue: assignment.count == 2 ? assignment[1] : nil)
    }
    var line = line
    let abstract = line.hasSuffix(" {abstract}")
    if abstract { line.removeLast(" {abstract}".count) }
    let isStatic = line.hasSuffix(" {static}")
    if isStatic { line.removeLast(" {static}".count) }
    let visibility = Visibility(rawValue: String(line.prefix(1)))
    let body = String(line.dropFirst(visibility == nil ? 0 : 1)).trimmingCharacters(
      in: .whitespaces)
    var params: [Parameter]?
    var signature = body
    if let open = body.firstIndex(of: "("), !body[..<open].contains(":") {
      guard let close = body.lastIndex(of: ")"), close > open else { throw bad }
      let args = String(body[body.index(after: open)..<close])
      params = args.isEmpty ? [] : try split(args, ",").map(value)
      signature = String(body[..<open]) + String(body[body.index(after: close)...])
    }
    let result = try value(signature)
    return Member(
      id: UUID(), name: result.name, kind: params == nil ? .attribute : .operation,
      visibility: visibility, isStatic: isStatic ? true : nil, isAbstract: abstract ? true : nil,
      type: result.type,
      defaultValue: result.defaultValue, parameters: params, source: nil)
  }
}

extension Project {
  package struct DiagramInUse: Error {
    package let references: [String]
  }

  package func removingDiagram(_ id: UUID) throws -> Project {
    guard let diagram = diagrams.first(where: { $0.id == id }) else {
      throw ProjectError("Unknown diagram")
    }
    var copy = document
    copy.diagrams.removeAll { $0.id == id }

    // Only guard classes losing their last view. The shared model stays intact.
    let shown = Set(diagram.nodes.map(\.elementId))
    let last = shown.subtracting(copy.diagrams.flatMap { $0.nodes.map(\.elementId) })
    if !last.isEmpty {
      let operations = Set(last.flatMap { classes[$0]?.members ?? [] }.map(\.id))
      var references: [String] = []
      for other in copy.diagrams {
        guard let sequence = other.sequence else { continue }
        if sequence.participants.contains(where: { $0.classId.map(last.contains) == true })
          || sequence.orderedEvents.contains(where: {
            $0.operationId.map(operations.contains) == true
          })
        {
          references.append(other.name)
        }
      }
      for item in document.model.classes where !last.contains(item.id) {
        if (item.members ?? []).contains(where: { member in
          member.type?.classId.map(last.contains) == true
            || member.parameters?.contains { $0.type?.classId.map(last.contains) == true } == true
        }) {
          references.append(item.name)
        }
      }
      for edge in document.model.relations {
        if last.contains(edge.from), !last.contains(edge.to), let other = classes[edge.to] {
          references.append(other.name)
        }
        if last.contains(edge.to), !last.contains(edge.from), let other = classes[edge.from] {
          references.append(other.name)
        }
      }
      if !references.isEmpty { throw DiagramInUse(references: Set(references).sorted()) }
    }
    return try Project(document: copy, unknownField: unknownField)
  }
}
