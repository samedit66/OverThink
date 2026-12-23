import Foundation

extension Project {
  public var styleNames: [String] { (document.styles ?? [:]).keys.sorted() }

  public func styled(_ element: UUID, in diagram: UUID, style: String?) throws -> Project {
    try applying(Appearance(name: style), to: element, in: diagram)
  }

  public func addingStyle(_ name: String, fill: String) throws -> Project {
    try savingStyle(Style(fill: fill), named: name)
  }

  public func members(of id: UUID) -> [(id: UUID, name: String, signature: String)] {
    (classes[id]?.members ?? []).map { ($0.id, $0.name, signature($0)) }
  }

  public func toggleMember(_ member: UUID, of owner: UUID, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, _ in
      guard let i = view.nodes.firstIndex(where: { $0.elementId == owner }) else {
        throw ProjectError("Unknown class")
      }
      var hidden = view.nodes[i].hiddenMembers ?? []
      if let j = hidden.firstIndex(of: member) {
        hidden.remove(at: j)
      } else {
        hidden.append(member)
      }
      view.nodes[i].hiddenMembers = hidden
    }
  }

  public func removingMember(_ id: UUID, of owner: UUID) throws -> Project {
    guard classes[owner]?.members?.contains(where: { $0.id == id }) == true,
      let index = document.model.classes.firstIndex(where: { $0.id == owner })
    else { throw ProjectError("Unknown member") }
    var copy = document
    copy.model.classes[index].members?.removeAll { $0.id == id }
    func unlink(_ events: inout [SequenceDiagram.Event]) {
      for i in events.indices {
        if events[i].operationId == id {
          let label = message(events[i])
          events[i].operationId = nil
          events[i].text = label
        }
        if var branches = events[i].branches {
          for j in branches.indices { unlink(&branches[j].events) }
          events[i].branches = branches
        }
      }
    }
    for i in copy.diagrams.indices {
      if let j = copy.diagrams[i].nodes.firstIndex(where: { $0.elementId == owner }) {
        copy.diagrams[i].nodes[j].hiddenMembers?.removeAll { $0 == id }
      }
      if var seq = copy.diagrams[i].sequence {
        unlink(&seq.events)
        copy.diagrams[i].sequence = seq
      }
    }
    return try Project(document: copy, unknownField: unknownField)
  }

  public func deletionSummary(_ id: UUID) -> String {
    let (count, edges, participants) = deletionCounts(id)
    return
      "Remove \(count) diagram views and \(edges) relations. Keep \(participants) participants, linked messages and type references as text."
  }

  package func deletionCounts(_ id: UUID) -> (views: Int, relations: Int, participants: Int) {
    let count = diagrams.filter { $0.nodes.contains { $0.elementId == id } }.count
    let edges = relations.values.filter { $0.from == id || $0.to == id }.count
    let participants = diagrams.reduce(0) {
      $0 + ($1.sequence?.participants.filter { $0.classId == id }.count ?? 0)
    }
    return (count, edges, participants)
  }

  public func removingClass(_ id: UUID) throws -> Project {
    guard let item = classes[id] else { throw ProjectError("Unknown class") }
    var result = self
    for member in item.members ?? [] where member.kind == .operation {
      result = try result.removingMember(member.id, of: id)
    }
    var copy = result.document
    let edges = Set(relations.values.filter { $0.from == id || $0.to == id }.map(\.id))
    copy.model.relations.removeAll { edges.contains($0.id) }
    copy.model.classes.removeAll { $0.id == id }
    let plain = ValueType(text: item.name, classId: nil)
    for i in copy.model.classes.indices {
      guard var members = copy.model.classes[i].members else { continue }
      for j in members.indices {
        if members[j].type?.classId == id { members[j].type = plain }
        if var params = members[j].parameters {
          for k in params.indices where params[k].type?.classId == id { params[k].type = plain }
          members[j].parameters = params
        }
      }
      copy.model.classes[i].members = members
    }
    for i in copy.diagrams.indices {
      try detachNotes(from: id, in: &copy.diagrams[i])
      copy.diagrams[i].nodes.removeAll { $0.elementId == id }
      copy.diagrams[i].relations.removeAll { edges.contains($0) }
      copy.diagrams[i].routes?.removeAll { edges.contains($0.relationId) }
      if var seq = copy.diagrams[i].sequence {
        for j in seq.participants.indices where seq.participants[j].classId == id {
          seq.participants[j].classId = nil
          if seq.participants[j].name == nil { seq.participants[j].name = item.name }
        }
        copy.diagrams[i].sequence = seq
      }
    }
    return try Project(document: copy, unknownField: unknownField)
  }
}

extension Project {
  func detachNotes(from id: UUID, in diagram: inout Diagram) throws {
    guard var notes = diagram.notes, notes.contains(where: { $0.anchorId == id }) else { return }
    let preview = try Preview(project: self, diagram: diagram)
    for i in notes.indices where notes[i].anchorId == id {
      notes[i] = preview.reanchoring(notes[i], to: nil)
    }
    diagram.notes = notes
  }

  package func editingSignature(_ line: String, of original: Member) throws -> Member {
    let parsed = try Member.parse(line.trimmingCharacters(in: .whitespaces))
    guard (parsed.kind == .operation) == (original.kind == .operation) else {
      throw ProjectError("Invalid signature")
    }
    var result = original
    result.name = parsed.name
    if (original.isStatic == true) != (parsed.isStatic == true) {
      result.isStatic = parsed.isStatic
    }
    if (original.isAbstract == true) != (parsed.isAbstract == true) {
      result.isAbstract = parsed.isAbstract
    }
    result.visibility = parsed.visibility
    result.defaultValue = parsed.defaultValue
    if typeName(original.type) != typeName(parsed.type) { result.type = parsed.type }
    let old = original.parameters ?? []
    var unused = old
    let names = Set((parsed.parameters ?? []).map(\.name))
    result.parameters = parsed.parameters?.enumerated().map { index, value in
      let match =
        unused.firstIndex { $0.name == value.name }
        ?? (old.indices.contains(index) && !names.contains(old[index].name)
          ? unused.firstIndex { $0.id == old[index].id } : nil)
      guard let match else { return value }
      var item = unused.remove(at: match)
      item.name = value.name
      item.defaultValue = value.defaultValue
      if typeName(item.type) != typeName(value.type) { item.type = value.type }
      return item
    }
    return result
  }
}

extension Project {
  package func replacingMembers(_ text: String, of owner: UUID, operations: Bool) throws -> Project
  {
    guard let index = document.model.classes.firstIndex(where: { $0.id == owner }) else {
      throw ProjectError("Unknown class")
    }
    let original = classes[owner]?.members ?? []
    let kind: Member.Kind = operations ? .operation : .attribute
    var unused = original.filter { $0.kind == kind }
    var lines: [(String, Member)] = []
    var unmatched = Set<Int>()
    for (i, line) in text.components(separatedBy: .newlines).enumerated() {
      let value = line.trimmingCharacters(in: .whitespaces)
      if value.isEmpty { continue }
      // Reserve unchanged overloads, including stored text outside the input grammar.
      if let match = unused.firstIndex(where: { signature($0) == value }) {
        lines.append((value, unused.remove(at: match)))
      } else if let parsed = try? Member.parse(value), (parsed.kind == .operation) == operations {
        unmatched.insert(lines.count)
        lines.append((value, parsed))
      } else {
        throw ProjectError("Invalid signature on line \(i+1): \(value)", signatureLine: i + 1)
      }
    }
    var result = lines.map { $0.1 }
    for byName in [true, false] {
      for i in lines.indices where unmatched.contains(i) {
        let match = unused.firstIndex { old in
          byName ? old.name == lines[i].1.name : unused.count == unmatched.count
        }
        if let match {
          let old = unused.remove(at: match)
          result[i] = try editingSignature(lines[i].0, of: old)
          unmatched.remove(i)
        }
      }
    }
    var project = self
    for old in unused { project = try project.removingMember(old.id, of: owner) }
    var copy = project.document
    var iterator = result.makeIterator()
    var merged = original.compactMap {
      $0.kind == kind ? iterator.next() : $0
    }
    while let next = iterator.next() { merged.append(next) }
    copy.model.classes[index].members = merged
    return try Project(document: copy, unknownField: unknownField)
  }
}

extension Document {
  // A metadata edit must not move existing views or attach them to a distant frame.
  package mutating func reconcilePackage(of id: UUID, from original: Document) {
    guard let index = model.classes.firstIndex(where: { $0.id == id }),
      let previous = original.model.classes.first(where: { $0.id == id }),
      model.classes[index].package != previous.package
        || model.classes[index].enclosingClassId != previous.enclosingClassId
    else { return }
    model.classes[index].packageId = nil
    if model.classes[index].enclosingClassId != nil { model.classes[index].package = nil }
    model.migratePackages()
    let item = model.classes[index]
    for i in diagrams.indices {
      guard let j = diagrams[i].nodes.firstIndex(where: { $0.elementId == id }),
        let owner = diagrams[i].nodes[j].container,
        let box = diagrams[i].containers?.first(where: { $0.id == owner }),
        box.packageId != nil ? box.packageId != item.packageId : box.name != item.package
      else { continue }
      diagrams[i].nodes[j].container = nil
    }
  }
}
