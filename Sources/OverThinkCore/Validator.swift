import Foundation

struct Validator {
  let styles: [String: Style]
  var ids = Set<UUID>()
  var classes = [UUID: Classifier]()
  var relations = [UUID: Relation]()
  var operations = [UUID: UUID]()
  var subjects = [UUID: Subject]()
  var links = [UUID: UseLink]()

  func require(_ valid: Bool, _ message: @autoclosure () -> String) throws {
    if !valid { throw ProjectError(message()) }
  }

  mutating func register(_ id: UUID, _ name: String = "_") throws {
    try require(ids.insert(id).inserted, "Duplicate UUID \(id)")
    try require(
      !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty name for \(id)")
  }

  func checkStyle(_ value: Style, _ name: String) throws {
    try require(!name.isEmpty && (value.lineWidth ?? 1) > 0, "Invalid style \(name)")
    if let arrow = value.arrow {
      try require(
        [arrow.width, arrow.length, arrow.dash, arrow.spacing].allSatisfy {
          (0.1...512).contains($0 ?? 1)
        } && (0...512).contains(arrow.radius ?? 0), "Invalid arrow dimensions")
    }
    for color in [
      value.fill, value.stroke, value.text, value.arrow?.headFill, value.arrow?.headStroke,
    ].compactMap({ $0 }) {
      try require(color.wholeMatch(of: /#[a-fA-F0-9]{6}/) != nil, "Invalid color \(color)")
    }
  }
  func style(_ key: String?, _ local: Style?) throws {
    if let local { try checkStyle(local, "local") }
    if let key { try require(styles[key] != nil, "Unknown style \(key)") }
  }

  func source(_ link: SourceLink?) throws {
    guard let link else { return }
    try require(
      !link.path.isEmpty && !link.path.hasPrefix("/") && !link.path.lowercased().hasSuffix(".ot")
        && (link.line ?? 1) > 0 && (link.column ?? 1) > 0
        && (link.column == nil || link.line != nil),
      "Invalid source link \(link.path)")
  }

  func type(_ value: ValueType?) throws {
    guard let value else { return }
    if let id = value.classId {
      try require(value.text == nil && classes[id] != nil, "Invalid type reference \(id)")
    } else {
      try require(value.text?.isEmpty == false, "Expected text or classId")
    }
  }

  mutating func validate(_ doc: Document) throws {
    try register(doc.id, doc.name)
    try validateSubjects(doc)
    for (name, value) in styles { try checkStyle(value, name) }
    for p in doc.model.packages ?? [] { try register(p.id, p.name) }
    try doc.model.validateHierarchy()
    var names: [String: Set<String>] = [:]
    for item in doc.model.classes {
      try register(item.id, item.name)
      try require(
        names[
          item.enclosingClassId?.uuidString ?? doc.model.packagePath(item.packageId) ?? item.package
            ?? "", default: []
        ].insert(item.name).inserted,
        "Duplicate class in package: \(item.name)")
      classes[item.id] = item
    }
    for item in doc.model.classes {
      try source(item.source)
      for member in item.members ?? [] {
        try register(member.id, member.name)
        try source(member.source)
        try type(member.type)
        if member.kind == .operation {
          operations[member.id] = item.id
        } else {
          try require(member.parameters == nil, "Parameters require an operation")
        }
        for param in member.parameters ?? [] {
          try register(param.id, param.name)
          try type(param.type)
        }
      }
    }
    for edge in doc.model.relations {
      try register(edge.id)
      try require(
        classes[edge.from] != nil && classes[edge.to] != nil, "Missing endpoint for \(edge.id)")
      relations[edge.id] = edge
    }
    for diagram in doc.diagrams {
      try register(diagram.id, diagram.name)
      for box in diagram.containers ?? [] {
        try register(box.id, box.name)
        try style(box.style, box.overrides)
        try require(
          diagram.type != .sequence && box.width >= 100 && box.height >= 60
            && [box.x, box.y, box.width, box.height].allSatisfy { abs($0) < 1e9 },
          "Invalid container")
      }
      try diagram.validateContainers(doc.model)
      for note in diagram.notes ?? [] {
        try register(note.id, note.text)
        try style(note.style, note.overrides)
        if let anchor = note.anchorId {
          try require(
            diagram.nodes.contains { $0.elementId == anchor }
              || diagram.sequence?.participants.contains { $0.id == anchor } == true,
            "Invalid note anchor")
        }
        try require((note.x == nil) == (note.y == nil), "Incomplete note position")
      }
      if let sequence = diagram.sequence {
        try require(
          diagram.type == .sequence && diagram.nodes.isEmpty && diagram.relations.isEmpty
            && diagram.routes == nil, "Mixed diagram types")
        try validate(sequence)
      } else {
        try require(diagram.type != .sequence, "Missing sequence data")
        try validateGraphDiagram(diagram)
      }
    }
  }

  func validateGraphDiagram(_ diagram: Diagram) throws {
    var visible = Set<String>()
    for node in diagram.nodes {
      if let owner = node.container {
        try require(
          diagram.containers?.contains { $0.id == owner } == true
            && subjects[node.elementId]?.actor != true, "Invalid container reference")
      }
      if diagram.type == .useCase || diagram.type == .activity {
        try require(
          subjects[node.elementId] != nil
            && (subjects[node.elementId]?.activity != nil) == (diagram.type == .activity)
            && visible.insert(node.elementId.uuidString).inserted,
          "Invalid diagram node")
      } else {
        guard let item = classes[node.elementId] else {
          throw ProjectError("Unknown class \(node.elementId)")
        }
        try require(
          visible.insert(item.id.uuidString).inserted,
          "Duplicate class \(item.name) in \(diagram.name)")
      }
      try require(
        abs(node.x ?? 0) < 1e9 && abs(node.y ?? 0) < 1e9 && (node.x == nil) == (node.y == nil)
          && (node.width ?? 1) > 0 && (node.height ?? 1) > 0
          && (node.pinned != true || node.x != nil), "Invalid geometry for \(node.elementId)")
      try style(node.style, node.overrides)
      let members = Set((classes[node.elementId]?.members ?? []).map(\.id))
      try require(Set(node.hiddenMembers ?? []).isSubset(of: members), "Unknown hidden member")
    }
    let shown = Set(diagram.nodes.map(\.elementId))
    var edges = Set<UUID>()
    for id in diagram.relations {
      if diagram.type == .useCase || diagram.type == .activity {
        guard edges.insert(id).inserted, let link = links[id], shown.contains(link.from),
          shown.contains(link.to)
        else { throw ProjectError("Invalid diagram link") }
        continue
      }
      guard edges.insert(id).inserted, let edge = relations[id], shown.contains(edge.from),
        shown.contains(edge.to)
      else {
        throw ProjectError("Invalid or repeated relation \(id) in \(diagram.name)")
      }
    }
    for route in diagram.routes ?? [] {
      try require(edges.remove(route.relationId) != nil, "Invalid or duplicate route")
      try validateLabel(route.label)
      try require(
        [route.source, route.target].allSatisfy { (0...1).contains($0?.fraction ?? 0.5) }
          && route.points.allSatisfy { abs($0.x) < 1e9 && abs($0.y) < 1e9 },
        "Invalid route geometry")
      try style(route.style, route.overrides)
    }
  }

  mutating func validate(_ sequence: SequenceDiagram) throws {
    var participants = [UUID: SequenceDiagram.Participant]()
    for p in sequence.participants {
      try register(p.id, p.name ?? classes[p.classId ?? p.id]?.name ?? "")
      if let id = p.classId { try require(classes[id] != nil, "Unknown participant class \(id)") }
      try style(p.style, p.overrides)
      participants[p.id] = p
    }
    try validate(sequence.events, participants)
  }

  mutating func validate(
    _ events: [SequenceDiagram.Event], _ participants: [UUID: SequenceDiagram.Participant]
  ) throws {
    for event in events {
      try register(event.id)
      try validateLabel(event.label)
      try style(event.style, event.overrides)
      try require((event.gap ?? 0) >= 0, "Negative gap")
      switch event.kind {
      case .alt, .par, .opt, .loop:
        guard let branches = event.branches, !branches.isEmpty,
          event.from == nil, event.to == nil, event.operationId == nil
        else { throw ProjectError("Invalid fragment \(event.id)") }
        try require(
          event.kind == .alt || event.kind == .par || branches.count == 1,
          "Expected a single branch")
        for branch in branches { try validate(branch.events, participants) }
      case .activate, .deactivate, .note:
        guard let to = event.to, participants[to] != nil, event.from == nil,
          event.operationId == nil, event.branches == nil
        else { throw ProjectError("Invalid target for \(event.id)") }
        if event.kind == .note { try require(event.text?.isEmpty == false, "Missing note text") }
      default:
        guard let from = event.from, let to = event.to, participants[from] != nil,
          let target = participants[to], event.branches == nil
        else { throw ProjectError("Invalid message \(event.id)") }
        if event.kind == .self { try require(from == to, "Self message must return to sender") }
        if let id = event.operationId {
          guard let owner = operations[id], target.classId == nil || target.classId == owner else {
            throw ProjectError("Invalid operation \(id) for receiver \(to)")
          }
        }
      }
    }
  }
}
