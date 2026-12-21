import Foundation

package struct TransactionResult {
  package let project: Project
  package let refs: [String: String]
  package let changes: [Change]
  package let warnings: [String]
}

extension Project {
  package func transaction(_ ops: [JSONObject]) throws -> TransactionResult {
    guard unknownField == nil, !ops.isEmpty else {
      throw ProjectError("Read-only or empty transaction")
    }
    var next = self
    var refs = [String: String]()
    func resolved(_ item: Any) throws -> Any {
      if let dict = item as? JSONObject {
        if dict.count == 1, let key = dict["ref"] as? String {
          guard let id = refs[key] else { throw ProjectError("Unknown ref " + key) }
          return id
        }
        return try dict.mapValues(resolved)
      }
      if let array = item as? [Any] { return try array.map(resolved) }
      return item
    }
    for (index, raw) in ops.enumerated() {
      do {
        let op = try raw.mapValues(resolved)
        let (p, id) = try next.perform(op)
        if let key = op["ref"] as? String {
          guard !key.isEmpty, refs[key] == nil, let id else {
            throw ProjectError("Duplicate or invalid ref")
          }
          refs[key] = id.uuidString
        }
        next = p
      } catch { throw ProjectError("operations[\(index)] \(raw["op"] ?? "?"): \(error)") }
    }
    let warnings = try next.diagrams.flatMap { try Preview(project: next, diagram: $0).warnings }
    return try TransactionResult(
      project: next, refs: refs, changes: changes(to: next), warnings: warnings)
  }

  private func perform(_ o: JSONObject) throws -> (Project, UUID?) {
    func string(_ k: String) throws -> String {
      guard let s = o[k] as? String, !s.isEmpty else { throw ProjectError("Missing " + k) }
      return s
    }
    func uuid(_ k: String = "id") throws -> UUID {
      guard let id = UUID(uuidString: try string(k)) else {
        throw ProjectError("Invalid UUID " + k)
      }
      return id
    }
    func diagram() throws -> Diagram { try select(o["diagram"] as? String) }
    func point() throws -> CGPoint {
      guard let x = o["x"] as? Double, let y = o["y"] as? Double, x.isFinite, y.isFinite else {
        throw ProjectError("Expected x and y")
      }
      return CGPoint(x: x, y: y)
    }
    func destination() throws -> EventDestination {
      if o["before"] != nil { return try .before(uuid("before")) }
      if o["after"] != nil { return try .after(uuid("after")) }
      if o["fragment"] != nil { return try .branch(uuid("fragment"), o["branch"] as? Int ?? 0) }
      return .end
    }
    let op = try string("op")
    guard Self.operations.contains(op) else { throw ProjectError("Unknown operation " + op) }
    guard let keys = Self.operationKeys[op], Set(o.keys).isSubset(of: keys.union(["op", "ref"])),
      o["fields"] == nil || o["fields"] is JSONObject,
      o["diagram"] == nil || o["diagram"] is String
    else { throw ProjectError("Invalid argument for " + op) }
    let selector = o["diagram"] as? String
    var fields = o["fields"] as? JSONObject ?? [:]
    for key in [
      "name", "visibility", "details", "style", "pinned", "width", "height", "fill", "stroke",
      "text", "lineWidth",
    ] where o[key] != nil { fields[key] = o[key] }
    if var parameters = fields["parameters"] as? [JSONObject] {
      for index in parameters.indices where parameters[index]["id"] == nil {
        parameters[index]["id"] = UUID().uuidString
      }
      fields["parameters"] = parameters
    }
    switch op {
    case "project.update": return try (renamed(document.id, to: string("name")), nil)
    case "diagram.create":
      guard let kind = Diagram.Kind(rawValue: try string("type")) else {
        throw ProjectError("Invalid diagram type")
      }
      let p = try addingDiagram(string("name"), kind: kind)
      return (p, p.diagrams.last?.id)
    case "diagram.delete": return try (removingDiagram(diagram().id), nil)
    case "diagram.update": return try (renamed(diagram().id, to: string("name")), nil)
    case "diagram.duplicate":
      let d = try diagram()
      var data = try jsonObject(JSONEncoder().encode(d))
      var ids = [String: String]()
      func collect(_ x: Any) {
        if let obj = x as? JSONObject {
          if let id = obj["id"] as? String { ids[id] = UUID().uuidString }
          obj.values.forEach(collect)
        } else if let a = x as? [Any] {
          a.forEach(collect)
        }
      }
      func remap(_ x: Any) -> Any {
        if let a = x as? [Any] { return a.map(remap) }
        if let obj = x as? JSONObject { return obj.mapValues(remap) }
        if let s = x as? String, let id = ids[s] { return id }
        return x
      }
      collect(data)
      data = data.mapValues(remap)
      data["name"] = try string("name")
      var doc = document
      doc.diagrams.append(try JSONDecoder().decode(Diagram.self, from: jsonData(data)))
      return try (Project(document: doc), doc.diagrams.last?.id)
    case "element.create", "container.create", "sequence.participant.create":
      let d = try diagram()
      let type = try string("type")
      let name = try string("name")
      guard (op == "container.create") == ["system", "package", "swimlane"].contains(type),
        (op == "sequence.participant.create") == (d.type == .sequence && type != "note")
      else { throw ProjectError("Invalid creation type") }
      let position = o["x"] == nil && o["y"] == nil ? nil : try point()
      let p =
        try type == "note"
        ? addingNote(name, in: d.id, at: position)
        : adding(name, kind: type, in: d.id, at: position)
      let view = try p.select(d.id.uuidString)
      let id =
        type == "note"
        ? view.notes?.last?.id
        : ["system", "package", "swimlane"].contains(type)
          ? view.containers?.last?.id : p.elements(in: view).last?.id
      if let id, let extra = o["fields"] as? JSONObject {
        return try (
          p.patch(id, fields: extra, view: type == "note" || op != "element.create" ? d.id : nil),
          id
        )
      }
      return (p, id)
    case "element.move":
      return try (
        positioned(uuid(), in: diagram().id, at: point(), pinned: o["pinned"] as? Bool ?? true), nil
      )
    case "element.show":
      let id = try uuid()
      return try (
        modifying(diagram().id) { d, _ in
          guard !d.nodes.contains(where: { $0.elementId == id }) else {
            throw ProjectError("Already visible")
          }
          d.nodes.append(Node(elementId: id))
        }, nil
      )
    case "element.remove", "container.delete", "sequence.participant.delete":
      let d = try diagram()
      let id = try uuid()
      if op == "container.delete", d.containers?.contains(where: { $0.id == id }) != true {
        throw ProjectError("Unknown element")
      }
      if op == "sequence.participant.delete",
        d.sequence?.participants.contains(where: { $0.id == id }) != true
      {
        throw ProjectError("Unknown element")
      }
      if d.notes?.contains(where: { $0.id == id }) == true {
        return try (modifying(d.id) { v, _ in v.notes?.removeAll { $0.id == id } }, nil)
      }
      guard
        elements(in: d).contains(where: { $0.id == id })
          || d.containers?.contains(where: { $0.id == id }) == true
      else { throw ProjectError("Unknown element") }
      return try (removingView(id, in: d.id), nil)
    case "element.delete":
      let id = try uuid()
      guard o["cascade"] as? Bool == true else {
        throw ProjectError("dependency_conflict: use cascade. " + deletionSummary(id))
      }
      if subjects[id] != nil {
        var p = self
        for d in diagrams where d.nodes.contains(where: { $0.elementId == id }) {
          p = try p.removingView(id, in: d.id)
        }
        var doc = p.document
        doc.model.subjects?.removeAll { $0.id == id }
        doc.model.links?.removeAll { $0.from == id || $0.to == id }
        return try (Project(document: doc), nil)
      }
      return try (removingClass(id), nil)
    case "container.collapse", "container.expand":
      return try (folding(uuid(), collapsed: op.hasSuffix("collapse")), nil)
    case "member.create":
      let owner = try uuid(o["owner"] != nil ? "owner" : "class")
      var doc = document
      guard let i = doc.model.classes.firstIndex(where: { $0.id == owner }),
        let kind = Member.Kind(rawValue: try string("type"))
      else { throw ProjectError("Invalid member or owner") }
      let id = UUID()
      let member = try Member(id: id, name: string("name"), kind: kind)
      doc.model.classes[i].members = (doc.model.classes[i].members ?? []) + [member]
      return try (Project(document: doc).patch(id, fields: fields), id)
    case "member.move":
      let id = try uuid()
      var doc = document
      guard
        let i = doc.model.classes.firstIndex(where: {
          $0.members?.contains(where: { $0.id == id }) == true
        }),
        var members = doc.model.classes[i].members,
        let j = members.firstIndex(where: { $0.id == id }),
        let index = o["index"] as? Int, members.indices.contains(index)
      else { throw ProjectError("Invalid member index") }
      members.insert(members.remove(at: j), at: index)
      doc.model.classes[i].members = members
      return try (Project(document: doc), nil)
    case "member.delete", "member.toggle":
      let id = try uuid()
      guard
        let owner = classes.values.first(where: {
          $0.members?.contains(where: { $0.id == id }) == true
        })
      else { throw ProjectError("Unknown member") }
      return try (
        op == "member.delete"
          ? removingMember(id, of: owner.id) : toggleMember(id, of: owner.id, in: diagram().id), nil
      )
    case "relation.create", "sequence.message.create":
      let d = try diagram()
      guard (op == "sequence.message.create") == (d.type == .sequence) else {
        throw ProjectError("Invalid relation type")
      }
      let label = o["label"] as? String ?? ""
      var p = try connecting(
        uuid("from"), uuid("to"), kind: string("type"), label: label, in: d.id,
        destination: destination(), operation: o["operation"] == nil ? nil : uuid("operation"))
      let view = try p.select(d.id.uuidString)
      let previous = Set(timeline(in: d).map(\.id))
      let id =
        view.relations.last ?? p.timeline(in: view).first(where: { !previous.contains($0.id) })?.id
      if d.type == .class, !label.isEmpty, let id {
        p = try p.captioning(id, in: d.id, title: label)
      }
      return (p, id)
    case "relation.delete", "relation.remove":
      let id = try uuid()
      let view = try diagram()
      guard view.relations.contains(id) else { throw ProjectError("Unknown element") }
      return try (removingRelation(id, in: view.id, everywhere: op == "relation.delete"), nil)
    case "sequence.fragment.create":
      let d = try diagram()
      let p = try changingEvent(
        uuid(), in: d.id, .wrap(string("type"), o["condition"] as? String ?? ""))
      let old = Set(timeline(in: d).map(\.id))
      return try (
        p, p.timeline(in: p.select(d.id.uuidString)).first(where: { !old.contains($0.id) })?.id
      )
    case "sequence.branch.update", "sequence.branch.delete":
      let id = try uuid()
      guard let index = o["branch"] as? Int else { throw ProjectError("Missing branch") }
      return try (
        modifying(diagram().id) { view, _ in
          guard
            try view.sequence?.events.editEvent(
              id,
              { items, i in
                guard let branches = items[i].branches, branches.indices.contains(index) else {
                  throw ProjectError("Invalid branch")
                }
                if op == "sequence.branch.delete" {
                  guard branches[index].events.isEmpty else {
                    throw ProjectError("dependency_conflict: nonempty branch")
                  }
                  items[i].branches?.remove(at: index)
                } else {
                  items[i].branches?[index].condition = try string("condition")
                }
              }) == true
          else { throw ProjectError("Unknown fragment") }
        }, nil
      )
    case "sequence.branch.create":
      let id = try uuid()
      return try (
        modifying(diagram().id) { view, _ in
          guard
            try view.sequence?.events.editEvent(
              id,
              { items, i in
                guard [.alt, .par].contains(items[i].kind) else {
                  throw ProjectError("Expected alt or par")
                }
                items[i].branches?.append(.init(condition: o["condition"] as? String, events: []))
              }) == true
          else { throw ProjectError("Unknown fragment") }
        }, nil
      )
    case "sequence.event.move":
      return try (movingEvent(uuid(), in: diagram().id, to: destination()), nil)
    case "sequence.event.delete": return try (changingEvent(uuid(), in: diagram().id, .remove), nil)
    case "style.delete": return try (removingStyle(string("name")), nil)
    case "style.create", "style.update":
      let name = try string("name")
      fields["name"] = nil
      let old = document.styles?[name]
      guard Set(fields.keys).isSubset(of: ["fill", "stroke", "text", "lineWidth", "arrow"]) else {
        throw ProjectError("Unknown style field")
      }
      if op == "style.update", old == nil { throw ProjectError("Unknown style") }
      let values = try jsonObject(JSONEncoder().encode(old ?? Style())).merging(fields) { _, new in
        new
      }
      let style = try JSONDecoder().decode(Style.self, from: jsonData(values))
      return try (
        savingStyle(
          style, named: o["newName"] as? String ?? name,
          replacing: op == "style.update" ? name : nil), nil
      )
    case "layout":
      guard let mode = LayoutMode(rawValue: o["mode"] as? String ?? "hybrid") else {
        throw ProjectError("Invalid layout mode")
      }
      let selection = try (o["selection"] as? String).map { s in
        Set(
          try s.components(separatedBy: ",").map { value in
            guard let id = UUID(uuidString: value) else { throw ProjectError("Expected UUID") }
            return id
          })
      }
      var p = self
      if o["packages"] as? Bool == true {
        guard mode == .automatic, selection == nil else {
          throw ProjectError("Expected full automatic layout")
        }
        p = try groupedByPackage(selector)
      }
      if let name = o["nesting"] as? String {
        guard let nesting = Diagram.Nesting(rawValue: name) else {
          throw ProjectError("Invalid nesting")
        }
        p = try p.withNesting(nesting, in: selector)
      }
      return try (p.laidOut(selector, mode: mode, selection: selection), nil)
    default:
      let id = try uuid()
      var p = self
      if op == "member.update",
        !classes.values.contains(where: { $0.members?.contains(where: { $0.id == id }) == true })
      {
        throw ProjectError("Unknown member")
      }
      if op == "container.update",
        !diagrams.contains(where: { $0.containers?.contains(where: { $0.id == id }) == true })
      {
        throw ProjectError("Unknown container")
      }
      if op == "relation.update", relations[id] == nil && links[id] == nil {
        throw ProjectError("Unknown relation")
      }
      if op == "element.update", o["package"] != nil || o["owner"] != nil || o["root"] != nil {
        guard ["package", "owner", "root"].filter({ o[$0] != nil }).count == 1 else {
          throw ProjectError("Conflicting scope")
        }
        p = try scoped(
          id, package: o["package"] as? String, enclosing: o["owner"] == nil ? nil : uuid("owner"))
      }
      let newName = fields.removeValue(forKey: "name") as? String
      if let name = newName {
        if op == "element.update",
          diagrams.contains(where: { $0.notes?.contains { $0.id == id } == true })
        {
          guard fields["text"] == nil else {
            throw ProjectError("Specify either name or text for a note")
          }
          fields["text"] = name
        } else {
          p = try p.renamed(id, to: name)
        }
      }
      if let label = o["label"] as? String {
        p = try p.captioning(id, in: diagram().id, title: label)
      }
      if !fields.isEmpty {
        if op == "relation.update", selector != nil {
          p = try p.changingRoute(id, in: diagram().id) { _ in }
        }
        let local = selector == nil ? nil : try diagram().id
        p = try p.patch(id, fields: fields, view: local)
      } else if newName == nil && o["label"] == nil && o["package"] == nil && o["owner"] == nil
        && o["root"] == nil
      {
        throw ProjectError("Missing changes")
      }
      return (p, nil)
    }
  }

  // Patch one declaration or diagram-local representation, then validate the typed document.
  private func patch(_ id: UUID, fields: JSONObject, view: UUID? = nil) throws -> Project {
    guard
      Set(fields.keys).isDisjoint(with: [
        "version", "id", "elementId", "relationId", "diagrams", "model", "nodes", "relations",
        "events", "members", "sequence", "branches", "participants",
      ])
    else { throw ProjectError("Protected field") }
    var hits = 0
    func visit(_ x: Any) -> Any {
      if let array = x as? [Any] { return array.map(visit) }
      guard var obj = x as? JSONObject else { return x }
      let key = obj["id"] ?? obj["elementId"] ?? obj["relationId"]
      if key as? String == id.uuidString {
        hits += 1
        for (k, v) in fields { obj[k] = v is NSNull ? nil : v }
        return obj
      }
      return obj.mapValues(visit)
    }
    var root = try object
    if let view, var list = root["diagrams"] as? [JSONObject],
      let i = list.firstIndex(where: { $0["id"] as? String == view.uuidString })
    {
      list[i] = list[i].mapValues(visit)
      root["diagrams"] = list
    } else {
      root["model"] = root["model"].map(visit)
      if hits == 0 { root["diagrams"] = root["diagrams"].map(visit) }
    }
    guard hits == 1 else { throw ProjectError("Missing or ambiguous target") }
    let result = try Project(data: jsonData(root))
    if let key = result.unknownField { throw ProjectError("Unknown property " + key) }
    return result
  }
}
