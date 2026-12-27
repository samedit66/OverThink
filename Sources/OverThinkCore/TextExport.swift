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
    if !mermaid, diagram.type == .activity, let activity = plantUMLActivity(diagram, escape: safe) {
      lines += activity
    } else if diagram.type == .useCase || diagram.type == .activity {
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
        warnings.append(
          "Scenario descriptions, use case extension-point compartments and linked diagrams omitted."
        )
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
                case .initial: "@{ shape: f-circ, label: \"\" }"
                case .final: "(((●)))"
                case .decision, .merge: "{\"\(name)\"}"
                case .fork, .join: "@{ shape: fork, label: \"\" }"
                case .action: "(\"\(name)\")"
                case .timeEvent: "@{ shape: hourglass, label: \"\(name)\" }"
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
            let label = item.abstract == true ? "<i>\(name)</i>" : name
            lines.append((item.actor ? "actor" : "usecase") + " \"\(label)\" as \(id)")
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
        default: op = mermaid ? "-.->" : "..>"
        }
        if [.extend, .include].contains(link.kind) {
          let keyword = "«\(link.kind.rawValue)»"
          if mermaid {
            let label = [keyword, link.extensionNote.map(safe)].compactMap { $0 }.joined(
              separator: " — ")
            lines.append("\(key(link.from)) \(op)|\"\(label)\"| \(key(link.to))")
          } else {
            lines.append("\(key(link.from)) \(op) \(key(link.to)) : <<\(link.kind.rawValue)>>")
            if let note = link.extensionNote {
              let text = note.components(separatedBy: .newlines).map(safe).joined(separator: "\\n")
              lines.append("note on link: \(text)")
            }
          }
        } else {
          lines.append("\(key(link.from)) \(op) \(key(link.to))")
        }
      }
    } else if let sequence = diagram.sequence {
      let participants = Dictionary(uniqueKeysWithValues: sequence.participants.map { ($0.id, $0) })
      let involvement = sequence.orderedEvents.reduce(into: [UUID: [SequenceDiagram.Event]]()) {
        result, event in
        if let from = event.from { result[from, default: []].append(event) }
        if let to = event.to, to != event.from { result[to, default: []].append(event) }
      }
      let created = Set(
        sequence.participants.compactMap { p -> UUID? in
          guard let first = involvement[p.id]?.first, first.kind == .create, first.to == p.id,
            first.from != p.id
          else { return nil }
          return p.id
        })
      func declaration(_ p: SequenceDiagram.Participant) -> String {
        let kind = mermaid && p.kind != .actor ? "participant" : p.kind.rawValue
        let name = safe(lifelineLabel(p))
        return mermaid ? "\(kind) \(key(p.id)) as \(name)" : "\(kind) \"\(name)\" as \(key(p.id))"
      }
      for p in sequence.participants where !mermaid || !created.contains(p.id) {
        lines.append(declaration(p))
      }
      if sequence.numbered == true { lines.append("autonumber") }
      var manualDepth = [UUID: Int]()
      func appendEvents(_ events: [SequenceDiagram.Event]) {
        // Emit automatic activations only for paired events in the same branch.
        var automatic = Set<UUID>()
        if sequence.autoActivate == true {
          var stack = [UUID: [SequenceDiagram.Event]]()
          for e in events {
            switch e.kind {
            case .activate, .synchronous:
              if let id = e.to { stack[id, default: []].append(e) }
            case .reply, .deactivate:
              if let id = e.kind == .reply ? e.from : e.to, let start = stack[id]?.popLast(),
                start.kind == .synchronous
              {
                automatic.insert(start.id)
                automatic.insert(e.id)
              }
            default: break
            }
          }
        }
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
              var arrow: String
              switch event.kind {
              case .reply: arrow = mermaid ? "-->>" : "-->"
              case .asynchronous: arrow = mermaid ? "-)" : "->>"
              default: arrow = mermaid ? "->>" : "->"
              }
              var suffix = ""
              if event.kind == .create {
                if created.contains(to), involvement[to]?.first?.id == event.id,
                  let p = participants[to]
                {
                  arrow = mermaid ? "-->>" : "-->"
                  if mermaid { lines.append("create " + declaration(p)) } else { suffix = " **" }
                } else {
                  warnings.append(
                    "Creation on an existing lifeline exported as message: \(event.id)")
                }
              } else if event.kind == .destroy {
                if involvement[to]?.last?.id == event.id {
                  if mermaid {
                    lines.append("destroy \(key(to))")
                    arrow = "-x"
                  } else {
                    suffix = " !!"
                  }
                } else {
                  warnings.append(
                    "Destruction before the last lifeline event exported as message: \(event.id)")
                }
              }
              lines.append("\(key(from)) \(arrow) \(key(to))\(suffix): \(safe(message(event)))")
              if automatic.contains(event.id) {
                lines.append(
                  event.kind == .reply ? "deactivate " + key(from) : "activate " + key(to))
              }
            } else if event.kind == .note {
              lines.append("Note right of \(key(to)): \(safe(event.text ?? ""))")
            } else {
              if event.kind == .activate { manualDepth[to, default: 0] += 1 }
              if event.kind == .deactivate && !automatic.contains(event.id) {
                guard manualDepth[to, default: 0] > 0 else { continue }
                manualDepth[to, default: 0] -= 1
              }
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
          let visible = (item.members ?? []).filter { member in
            node.hiddenMembers?.contains(member.id) != true
              && (member.kind == .operation ? node.hideOperations : node.hideAttributes) != true
          }
          let compartmentOrder: [Member.Kind] = [.attribute, .operation, .literal]
          let members = compartmentOrder.flatMap { kind in visible.filter { $0.kind == kind } }
          for (index, member) in members.enumerated() {
            if !mermaid, member.kind == .literal, index > 0, members[index - 1].kind != .literal {
              body.append("  -- literals --")
            }
            let label = safe(diagramLabel(member))
            let isStatic = member.kind != .literal && member.isStatic == true
            if mermaid {
              body.append("  " + label + (member.abstractOperation ? "*" : isStatic ? "$" : ""))
              if member.abstractOperation && isStatic {
                warnings.append("Static marker omitted on abstract operation: \(member.name)")
              }
            } else {
              let marker =
                (isStatic ? "{static} " : "") + (member.abstractOperation ? "{abstract} " : "")
              body.append("  " + marker + label)
            }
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
