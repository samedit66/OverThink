import Foundation

public struct ProjectError: Error, CustomStringConvertible {
  public let description: String
  package let signatureLine: Int?
  public init(_ message: String) { self.init(message, signatureLine: nil) }
  init(_ message: String, signatureLine: Int?) {
    description = message
    self.signatureLine = signatureLine
  }
}

public struct Project {
  package private(set) var document: Document
  public let unknownField: String?
  public var name: String { document.name }
  public var diagrams: [Diagram] { document.diagrams }
  let classes: [UUID: Classifier]
  let relations: [UUID: Relation]
  package let subjects: [UUID: Subject]
  package let links: [UUID: UseLink]

  public init(data: Data) throws {
    let (doc, unknown) = try Document.read(data)
    try self.init(document: doc, unknownField: unknown)
  }

  package init(document: Document, unknownField: String? = nil) throws {
    var validator = Validator(styles: document.styles ?? [:])
    try validator.validate(document)
    self.document = document
    self.unknownField = unknownField
    classes = validator.classes
    relations = validator.relations
    subjects = validator.subjects
    links = validator.links
  }

  public func encoded() throws -> Data {
    if let unknownField {
      throw ProjectError("Read-only document: unrecognized field \(unknownField)")
    }
    return try document.encoded()
  }

  public func renamed(_ id: UUID, to name: String) throws -> Project {
    var copy = document
    if var item = subjects[id] {
      item.name = name
      return try updating(item)
    }
    for view in diagrams {
      if var box = view.containers?.first(where: { $0.id == id }) {
        box.name = name
        return try framing(box, in: view.id)
      }
    }
    if copy.id == id {
      copy.name = name
    } else if let i = copy.diagrams.firstIndex(where: { $0.id == id }) {
      copy.diagrams[i].name = name
    } else if let i = copy.model.classes.firstIndex(where: { $0.id == id }) {
      copy.model.classes[i].name = name
    } else if let i = copy.model.classes.firstIndex(where: {
      $0.members?.contains { $0.id == id } == true
    }),
      let j = copy.model.classes[i].members?.firstIndex(where: { $0.id == id })
    {
      copy.model.classes[i].members?[j].name = name
    } else {
      for (i, view) in copy.diagrams.enumerated() {
        if let j = view.sequence?.participants.firstIndex(where: { $0.id == id }) {
          copy.diagrams[i].sequence?.participants[j].name = name
          return try Project(document: copy, unknownField: unknownField)
        }
      }
      throw ProjectError("Unknown element \(id)")
    }
    return try Project(document: copy, unknownField: unknownField)
  }
  public func select(_ selector: String?) throws -> Diagram {
    if let selector, let id = UUID(uuidString: selector),
      let match = diagrams.first(where: { $0.id == id })
    {
      return match
    }
    let matches = diagrams.filter { selector == nil || $0.name == selector }
    guard matches.count == 1, let match = matches.first else {
      throw ProjectError("Select exactly one diagram with --diagram NAME or UUID")
    }
    return match
  }
}

extension Project {
  public enum LayoutMode: String { case hybrid, automatic, manual }
  public func laidOut(_ selector: String?, mode: LayoutMode = .hybrid, selection: Set<UUID>? = nil)
    throws -> Project
  {
    var diagram = try select(selector)
    if let selection {
      let ids = Set(elements(in: diagram).map(\.id))
      guard !selection.isEmpty, selection.isSubset(of: ids) else {
        throw ProjectError("Unknown selection")
      }
    }
    if mode == .manual { return self }
    if mode == .automatic {
      let hidden = diagram.projection(self)
      if let selection, diagram.type == .class || diagram.type == .activity {
        let baseline = try Preview(project: self, diagram: diagram)
        for i in diagram.nodes.indices
        where diagram.nodes[i].x == nil && !selection.contains(diagram.nodes[i].elementId) {
          if let r = baseline.frames[diagram.nodes[i].elementId] {
            diagram.nodes[i].x = r.minX
            diagram.nodes[i].y = r.minY
          }
        }
      }
      for i in diagram.nodes.indices
      where diagram.nodes[i].pinned != true && hidden[diagram.nodes[i].elementId] == nil
        && selection?.contains(diagram.nodes[i].elementId) != false
      {
        diagram.nodes[i].x = nil
        diagram.nodes[i].y = nil
      }
      if var sequence = diagram.sequence {
        for i in sequence.participants.indices
        where selection?.contains(sequence.participants[i].id) != false {
          sequence.participants[i].x = nil
        }
        diagram.sequence = sequence
      }
    }
    if mode == .automatic && diagram.type == .class {
      let result = try layered(diagram, selection: selection)
      return try modifying(diagram.id) { view, _ in view = result }
    }
    var layout = diagram
    if mode == .automatic { layout.nodes = connectedOrder(diagram) }
    let preview = try Preview(project: self, diagram: layout)
    let positions = preview.frames.mapValues(\.origin)
    var copy = document
    guard let index = copy.diagrams.firstIndex(where: { $0.id == diagram.id }) else {
      throw ProjectError("Missing diagram")
    }
    if var sequence = diagram.sequence {
      for i in sequence.participants.indices
      where sequence.participants[i].x == nil
        && selection?.contains(sequence.participants[i].id) != false
      {
        if let frame = preview.frames[sequence.participants[i].id] {
          sequence.participants[i].x = frame.minX
        }
      }
      copy.diagrams[index].sequence = sequence
    }
    for i in diagram.nodes.indices
    where diagram.nodes[i].x == nil && selection?.contains(diagram.nodes[i].elementId) != false {
      guard let position = positions[diagram.nodes[i].elementId] else {
        if diagram.projection(self)[diagram.nodes[i].elementId] != nil { continue }
        throw ProjectError("Missing position")
      }
      copy.diagrams[index].nodes[i].x = position.x
      copy.diagrams[index].nodes[i].y = position.y
    }
    return try Project(document: copy, unknownField: unknownField)
  }
}
