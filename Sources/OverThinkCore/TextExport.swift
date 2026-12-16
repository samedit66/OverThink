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
    if let sequence = diagram.sequence {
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
      for node in diagram.nodes {
        guard let item = classes[node.elementId] else { continue }
        let id = key(item.id)
        let name = safe(item.name)
        let kind = item.kind == .enumeration ? "enum" : item.kind.rawValue
        let declaration = mermaid ? "class \(id)[\"\(name)\"]" : "\(kind) \"\(name)\" as \(id)"
        var body: [String] = []
        if mermaid && item.kind != .class { body.append("  <<\(item.kind.rawValue)>>") }
        for member in item.members ?? [] {
          if node.hiddenMembers?.contains(member.id) == true { continue }
          if member.kind == .operation ? node.hideOperations == true : node.hideAttributes == true {
            continue
          }
          body.append("  " + safe(signature(member)))
        }
        if body.isEmpty {
          lines.append(declaration)
        } else {
          lines += [declaration + " {"] + body + ["}"]
        }
        if item.package != nil || item.stereotypes != nil {
          warnings.append("Package or stereotypes omitted: \(item.name)")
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
