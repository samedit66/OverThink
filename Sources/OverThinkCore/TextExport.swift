import Foundation

extension Project {
  public func textExport(_ diagram: Diagram, format: String) throws -> (
    data: Data, warnings: [String]
  ) {
    guard ["puml", "mmd", "mermaid"].contains(format) else {
      throw ProjectError("Expected puml or mermaid")
    }
    let mermaid = format != "puml"
    var lines = [
      mermaid ? (diagram.type == .class ? "classDiagram" : "sequenceDiagram") : "@startuml"
    ]
    var warnings = ["Text export omits positions, styles and source links."]
    func safe(_ text: String) -> String {
      text.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(
        of: "\"", with: "'"
      ).replacingOccurrences(of: ";", with: ",")
    }
    func key(_ id: UUID) -> String { "E" + id.uuidString.replacingOccurrences(of: "-", with: "") }
    if diagram.type == .useCase || diagram.type == .activity {
      let activity = diagram.type == .activity
      if activity {
        if mermaid { lines = ["flowchart TD"] }
        warnings.append(
          mermaid
            ? "Activity symbols approximated as a flowchart."
            : "Activity symbols approximated as a state diagram.")
      } else if mermaid {
        lines = ["flowchart LR"]
        warnings.append("Use cases approximated as a flowchart.")
      }
      if !activity {
        warnings.append("Scenario descriptions, extension points and linked diagrams omitted.")
      }
      for group in [nil] + (diagram.containers ?? []).map(Optional.some) {
        if let group {
          lines.append(
            mermaid
              ? "subgraph \(key(group.id))[\"\(safe(group.name))\"]"
              : activity
                ? "state \"\(safe(group.name))\" as \(key(group.id)) {"
                : "rectangle \"\(safe(group.name))\" {")
        }
        for node in diagram.nodes where node.container == group?.id {
          guard let item = subjects[node.elementId] else { continue }
          let name = safe(item.name)
          let id = key(item.id)
          if let kind = item.activity {
            if mermaid {
              let shape: String =
                switch kind {
                case .initial: "((●))"
                case .final: "(((●)))"
                case .decision, .merge: "{\"\(name)\"}"
                case .fork, .join: "[\"\(name)\"]"
                case .action: "(\"\(name)\")"
                case .timeEvent: "(\"⌛ \(name)\")"
                }
              lines.append(id + shape)
            } else {
              let state: String =
                switch kind {
                case .initial: "\(id) <<start>>"
                case .final: "\(id) <<end>>"
                case .decision, .merge: "\(id) <<choice>>"
                case .fork, .join: "\(id) <<\(kind.rawValue)>>"
                case .action, .timeEvent: "\"\(name)\" as \(id)"
                }
              lines.append("state " + state)
            }
          } else if mermaid {
            lines.append(item.actor ? "\(id)[\"\(name)\"]" : "\(id)([\"\(name)\"])")
          } else {
            lines.append((item.actor ? "actor" : "usecase") + " \"\(name)\" as \(id)")
          }
        }
        if group != nil { lines.append(mermaid ? "end" : "}") }
      }
      for id in diagram.relations {
        guard let link = links[id] else { continue }
        if activity {
          let guardText = link.condition.map { "[" + safe($0) + "]" } ?? ""
          let title = safe(diagram.routes?.first { $0.relationId == id }?.label?.title ?? "")
          let text = [title, guardText].filter { !$0.isEmpty }.joined(separator: " ")
          let label = text.isEmpty ? "" : mermaid ? "|\"\(text)\"|" : " : \(text)"
          lines.append(
            key(link.from) + " -->" + (mermaid ? label : "") + " " + key(link.to)
              + (mermaid ? "" : label))
          continue
        }
        let op: String
        switch link.kind {
        case .association: op = mermaid ? "---" : "--"
        case .generalization: op = mermaid ? "-->|generalization|" : "--|>"
        default: op = mermaid ? "-. \(link.kind.rawValue) .->" : "..>"
        }
        let label =
          !mermaid && [.extend, .include].contains(link.kind) ? " : <<\(link.kind.rawValue)>>" : ""
        lines.append("\(key(link.from)) \(op) \(key(link.to))\(label)")
      }
    } else if let sequence = diagram.sequence {
      for p in sequence.participants {
        let kind = mermaid && p.kind != .actor ? "participant" : p.kind.rawValue
        let name = safe(participantName(p))
        lines.append(
          mermaid ? "\(kind) \(key(p.id)) as \(name)" : "\(kind) \"\(name)\" as \(key(p.id))")
      }
      if sequence.numbered == true { lines.append("autonumber") }
      func appendEvents(_ events: [SequenceDiagram.Event]) {
        for event in events {
          if let branches = event.branches {
            for (index, branch) in branches.enumerated() {
              let keyword =
                index == 0 ? event.kind.rawValue : (mermaid && event.kind == .par ? "and" : "else")
              lines.append(keyword + " " + safe(branch.condition ?? ""))
              appendEvents(branch.events)
            }
            lines.append("end")
          } else if let to = event.to {
            if let from = event.from {
              let arrow: String
              switch event.kind {
              case .reply: arrow = mermaid ? "-->>" : "-->"
              case .asynchronous: arrow = mermaid ? "-)" : "->>"
              default: arrow = mermaid ? "->>" : "->"
              }
              if event.kind == .create || event.kind == .destroy {
                warnings.append("Lifecycle exported as message: \(event.id)")
              }
              lines.append("\(key(from)) \(arrow) \(key(to)): \(safe(message(event)))")
            } else if event.kind == .note {
              lines.append("Note right of \(key(to)): \(safe(event.text ?? ""))")
            } else {
              lines.append("\(event.kind.rawValue) \(key(to))")
            }
          }
        }
      }
      appendEvents(sequence.events)
    } else {
      func emit(_ group: Container?) {
        if let group {
          if group.collapsed == true {
            warnings.append("Collapsed package expanded: " + group.name)
          }
          if mermaid {
            warnings.append("Package omitted: " + group.name)
          } else {
            lines.append("package \"\(safe(group.name))\" {")
          }
        }
        for node in diagram.nodes where node.container == group?.id {
          guard let item = classes[node.elementId] else { continue }
          let id = key(item.id)
          let name = safe(classTitle(item, in: diagram, grouped: true))
          let kind = item.kind == .enumeration ? "enum" : item.kind.rawValue
          let declaration = mermaid ? "class \(id)[\"\(name)\"]" : "\(kind) \"\(name)\" as \(id)"
          var body: [String] = []
          if mermaid && item.kind != .class { body.append("  <<\(item.kind.rawValue)>>") }
          for member in item.members ?? [] {
            if node.hiddenMembers?.contains(member.id) == true { continue }
            if member.kind == .operation ? node.hideOperations == true : node.hideAttributes == true
            {
              continue
            }
            body.append("  " + safe(signature(member)))
          }
          if body.isEmpty {
            lines.append(declaration)
          } else {
            lines += [declaration + " {"] + body + ["}"]
          }
          if (item.package != nil && node.container == nil) || item.stereotypes != nil {
            warnings.append("Package or stereotypes omitted: \(item.name)")
          }
        }
        for child in diagram.containers ?? [] where child.parentId == group?.id { emit(child) }
        if group != nil && !mermaid { lines.append("}") }
      }
      emit(nil)
      for node in diagram.nodes {
        if let owner = classes[node.elementId]?.enclosingClassId,
          diagram.nodes.contains(where: { $0.elementId == owner })
        {
          if mermaid {
            warnings.append("Nested class ownership omitted: " + key(node.elementId))
          } else {
            lines.append("\(key(owner)) +-- \(key(node.elementId))")
          }
        }
      }
      for id in diagram.relations {
        guard let edge = relations[id] else { continue }
        let arrow: String
        switch edge.kind {
        case .association: arrow = "--"
        case .directedAssociation: arrow = "-->"
        case .aggregation: arrow = "o--"
        case .composition: arrow = "*--"
        case .realization: arrow = "..|>"
        case .generalization: arrow = "--|>"
        case .dependency: arrow = "..>"
        }
        let first = edge.fromEnd?.multiplicity.map { " \"\(safe($0))\"" } ?? ""
        let second = edge.toEnd?.multiplicity.map { "\"\(safe($0))\" " } ?? ""
        let roles = [edge.fromEnd?.role, edge.toEnd?.role].compactMap { $0 }.map(safe).joined(
          separator: " / ")
        lines.append(
          "\(key(edge.from))\(first) \(arrow) \(second)\(key(edge.to))"
            + (roles.isEmpty ? "" : " : " + roles))
      }
    }
    if diagram.notes?.isEmpty == false { warnings.append("Diagram notes omitted") }
    if !mermaid { lines.append("@enduml") }
    return (Data((lines.joined(separator: "\n") + "\n").utf8), warnings)
  }
}
