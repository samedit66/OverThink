import Foundation

package enum ActivityKind: String, Codable, Sendable, CaseIterable {
  case initial, action, decision, merge, fork, join, timeEvent, final

  package var hasTitle: Bool { self == .action || self == .timeEvent }
}

package struct Subject: Codable, Sendable {
  package let id: UUID
  package var name: String
  package var actor: Bool
  package var activity: ActivityKind?
  package var ellipse: Bool {
    activity == .initial || activity == .final || (activity == nil && !actor)
  }
  package var diamond: Bool { activity == .decision || activity == .merge }
  package var rectangle, abstract: Bool?
  package var details, preconditions, main, alternatives, postconditions: String?
  package var points: [String]?
  package var sequences: [UUID]?
}

package struct UseLink: Codable, Sendable {
  package enum Kind: String, Codable, Sendable, CaseIterable {
    case association, include, extend, generalization, controlFlow
  }
  package let id: UUID
  package var kind: Kind
  package var from, to: UUID
  package static func allows(_ kind: Kind, from a: Subject, to b: Subject) -> Bool {
    guard a.id != b.id else { return false }
    if a.activity != nil || b.activity != nil {
      return kind == .controlFlow && a.activity != nil && b.activity != nil && a.activity != .final
        && b.activity != .initial
    }
    switch kind {
    case .controlFlow: return false
    case .association: return a.actor != b.actor
    case .include, .extend: return !a.actor && !b.actor
    case .generalization: return a.actor == b.actor
    }
  }
  package var condition, point: String?
  package var showCondition: Bool?

  var extensionNote: String? {
    guard kind == .extend else { return nil }
    let lines = [
      showCondition == false ? nil : condition.map { "condition: {\($0)}" },
      point.map { "extension point: \($0)" },
    ].compactMap { $0 }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }
}

package struct Container: Codable, Sendable {
  package static let defaultSize = CGSize(width: 520, height: 340)
  package let id: UUID
  package var name: String
  package var details, style: String?
  package var overrides: Style?
  package var parentId, packageId: UUID?
  package var collapsed: Bool?
  package var x, y, width, height: Double
  package init(id: UUID, name: String, x: Double, y: Double, width: Double, height: Double) {
    self.id = id
    self.name = name
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }
  var foldedFrame: CGRect {
    CGRect(x: x, y: y, width: max(160, measure(name, 15, true) + 56), height: 64)
  }
  package var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

extension Validator {
  mutating func validateSubjects(_ doc: Document) throws {
    let sequences = Set(doc.diagrams.filter { $0.type == .sequence }.map(\.id))
    for item in doc.model.subjects ?? [] {
      try register(item.id, item.name)
      subjects[item.id] = item
      if item.activity != nil {
        try require(
          !item.actor && item.points == nil && item.sequences == nil,
          "Invalid activity node")
      }
      try require(
        !item.actor || (item.points == nil && item.sequences == nil),
        "Actors cannot own extension points or scenarios")
      let points = item.points ?? []
      try require(
        Set(points).count == points.count && points.allSatisfy { !$0.isEmpty },
        "Invalid extension points")
      try require(Set(item.sequences ?? []).isSubset(of: sequences), "Unknown linked sequence")
    }
    for edge in doc.model.links ?? [] {
      try register(edge.id)
      guard let a = subjects[edge.from], let b = subjects[edge.to], a.id != b.id else {
        throw ProjectError("Invalid link endpoints")
      }
      links[edge.id] = edge
      try require(UseLink.allows(edge.kind, from: a, to: b), "Invalid link endpoints")
      if let point = edge.point {
        try require(
          edge.kind == .extend && b.points?.contains(point) == true, "Unknown extension point")
      }
    }
    for kind in [UseLink.Kind.include, .generalization] {
      var graph = [UUID: [UUID]]()
      for edge in doc.model.links ?? [] where edge.kind == kind {
        graph[edge.from, default: []].append(edge.to)
      }
      var done = Set<UUID>()
      var visiting = Set<UUID>()
      func visit(_ id: UUID) throws {
        if done.contains(id) { return }
        guard visiting.insert(id).inserted else { throw ProjectError("Cyclic " + kind.rawValue) }
        for next in graph[id] ?? [] { try visit(next) }
        visiting.remove(id)
        done.insert(id)
      }
      for id in graph.keys { try visit(id) }
    }
  }
}

extension Project {
  package func updating(_ item: Subject) throws -> Project {
    var copy = document
    guard let i = copy.model.subjects?.firstIndex(where: { $0.id == item.id }) else {
      throw ProjectError("Unknown element")
    }
    copy.model.subjects?[i] = item
    return try Project(document: copy, unknownField: unknownField)
  }
  package func updating(_ link: UseLink) throws -> Project {
    var copy = document
    guard let i = copy.model.links?.firstIndex(where: { $0.id == link.id }) else {
      throw ProjectError("Unknown link")
    }
    copy.model.links?[i] = link
    return try Project(document: copy, unknownField: unknownField)
  }
  package func captureCandidates(in rect: CGRect, diagram: Diagram, preview: Preview) -> Set<UUID> {
    Set(
      diagram.nodes.compactMap { node in
        let id = node.elementId
        guard node.container == nil, subjects[id]?.actor != true, let frame = preview.frames[id],
          rect.contains(CGPoint(x: frame.midX, y: frame.midY))
        else { return nil }
        return id
      })
  }

  package func framing(_ box: Container, in diagram: UUID) throws -> Project {
    if let id = box.packageId, let i = document.model.packages?.firstIndex(where: { $0.id == id }),
      document.model.packages?[i].name != box.name
    {
      var copy = document
      copy.model.packages?[i].name = box.name
      for j in copy.model.classes.indices where copy.model.classes[j].packageId != nil {
        copy.model.classes[j].package = copy.model.packagePath(copy.model.classes[j].packageId)
      }
      for j in copy.diagrams.indices {
        if let index = copy.diagrams[j].containers?.firstIndex(where: { $0.packageId == id }) {
          copy.diagrams[j].containers?[index].name = box.name
        }
      }
      return try Project(document: copy, unknownField: unknownField).framing(box, in: diagram)
    }
    return try modifying(diagram) { view, model in
      let preview = try Preview(project: self, diagram: view)
      if let i = view.containers?.firstIndex(where: { $0.id == box.id }),
        let old = view.containers?[i]
      {
        let subtree = view.descendants(of: box.id)
        if var boxes = view.containers {
          for j in boxes.indices where subtree.contains(boxes[j].id) && j != i {
            boxes[j].x += box.x - old.x
            boxes[j].y += box.y - old.y
          }
          view.containers = boxes
        }
        for j in view.nodes.indices where view.nodes[j].container.map(subtree.contains) == true {
          if box.x != old.x || box.y != old.y {
            let node = view.nodes[j]
            let r =
              preview.frames[node.elementId]
              ?? CGRect(x: node.x ?? old.x + 32, y: node.y ?? old.y + 60, width: 0, height: 0)
            view.nodes[j].x = r.minX + box.x - old.x
            view.nodes[j].y = r.minY + box.y - old.y
          }
          if old.name != box.name, box.packageId == nil, view.nodes[j].container == box.id,
            let k = model.classes.firstIndex(where: { $0.id == view.nodes[j].elementId })
          {
            model.assign(box, to: k)
          }
        }
        view.containers?[i] = box
      } else {
        view.containers = (view.containers ?? []) + [box]
        let captured = captureCandidates(in: box.rect, diagram: view, preview: preview)
        for j in view.nodes.indices where captured.contains(view.nodes[j].elementId) {
          let id = view.nodes[j].elementId
          view.nodes[j].container = box.id
          if let k = model.classes.firstIndex(where: { $0.id == id }) {
            model.assign(box, to: k)
          }
        }
      }
    }
  }
}

extension Project {
  package func addingSequence(for item: Subject) throws -> Project {
    var value = try addingDiagram(item.name, kind: .sequence)
    guard let id = value.diagrams.last?.id else { throw ProjectError("Unknown diagram") }
    var linked = item
    linked.sequences = (item.sequences ?? []) + [id]
    var seen = Set<UUID>()
    for edge in document.model.links ?? []
    where edge.kind == .association && (edge.from == item.id || edge.to == item.id) {
      let actor = edge.from == item.id ? edge.to : edge.from
      if seen.insert(actor).inserted, let name = subjects[actor]?.name {
        value = try value.adding(name, kind: "actor", in: id)
      }
    }
    return try value.updating(linked)
  }
}

extension Project {
  // Include and generalization must remain acyclic, even across diagrams.
  package func linkKinds(from: UUID, to: UUID, excluding id: UUID? = nil) -> [UseLink.Kind] {
    guard let a = subjects[from], let b = subjects[to] else { return [] }
    return UseLink.Kind.allCases.filter { kind in
      guard UseLink.allows(kind, from: a, to: b) else { return false }
      guard kind == .include || kind == .generalization else { return true }
      let outgoing = Dictionary(
        grouping: links.values.filter { $0.kind == kind && $0.id != id }, by: \.from)
      var pending = [to]
      var seen = Set<UUID>()
      while let node = pending.popLast() {
        if node == from { return false }
        if seen.insert(node).inserted {
          pending += (outgoing[node] ?? []).map(\.to)
        }
      }
      return true
    }
  }

  package func addingUseCaseArrow(from: UUID, to: UUID, kind: UseLink.Kind, in diagram: UUID) throws
    -> Project
  {
    try modifying(diagram) { view, model in
      guard view.type == .useCase else { throw ProjectError("Expected use case diagram") }
      let edge = UseLink(id: UUID(), kind: kind, from: from, to: to)
      model.links = (model.links ?? []) + [edge]
      view.relations.append(edge.id)
    }
  }
}
