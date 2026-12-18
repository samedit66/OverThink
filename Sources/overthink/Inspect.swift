import Foundation
import OverThinkCore

extension Command {
  func inspect(_ p: Project, _ result: inout JSONObject) throws {
    let selector = options["--diagram"]
    let root = try p.object
    func items(_ list: [(id: UUID, name: String)]) -> [JSONObject] {
      list.map { ["id": $0.id.uuidString, "name": $0.name] }
    }
    switch name {
    case "validate", "project.inspect", "diagram.list":
      var warnings = result["warnings"] as? [String] ?? []
      var total = 0
      var diagrams = [JSONObject]()
      var diagnostics = [JSONObject]()
      let selected = try selector.map { try p.select($0).id }
      for d in p.diagrams where selected == nil || selected == d.id {
        let v = try Preview(project: p, diagram: d)
        warnings += v.warnings
        total += v.intersections
        diagnostics += v.warnings.map { message -> JSONObject in
          let parts = message.split(separator: ":", maxSplits: 1)
          let code =
            parts.first.map { $0.lowercased().replacingOccurrences(of: " ", with: "_") }
            ?? "layout_warning"
          let ids = message.split(separator: " ").compactMap {
            UUID(uuidString: String($0))?.uuidString
          }
          return [
            "diagram": d.id.uuidString, "severity": "warning", "code": code, "message": message,
            "elements": ids,
          ]
        }
        diagrams.append([
          "id": d.id.uuidString, "name": d.name, "type": d.type.rawValue, "nodes": d.nodeCount,
          "relations": d.relationCount, "elements": items(p.elements(in: d)),
          "containers": items((d.containers ?? []).map { ($0.id, $0.name) }),
        ])
      }
      if has("strict"), !warnings.isEmpty { throw ProjectError(warnings.joined(separator: "\n")) }
      result["warnings"] = warnings
      result["diagnostics"] = diagnostics
      result["intersections"] = total
      result["result"] =
        has("full") ? root : ["id": p.document.id.uuidString, "diagrams": diagrams]
    case "diagram.inspect": result["result"] = try encoded(p.select(selector))
    case "element.list": result["result"] = try items(p.elements(in: p.select(selector)))
    case "member.list":
      guard let id = UUID(uuidString: try require("class")),
        let owner = p.document.model.classes.first(where: { $0.id == id })
      else { throw ProjectError("Unknown element") }
      result["result"] = try encoded(owner.members ?? [])
    case "style.list": result["result"] = try encoded(p.document.styles ?? [:])
    case "style.inspect":
      guard let style = try p.document.styles?[require("name")] else {
        throw ProjectError("Unknown style")
      }
      result["result"] = try encoded(style)
    default:
      guard let id = UUID(uuidString: try require("id")) else { throw ProjectError(usage) }
      var found: JSONObject?
      var paths = [String]()
      func visit(_ item: Any, _ path: String) {
        if let obj = item as? JSONObject {
          if obj["id"] as? String == id.uuidString { found = obj }
          for (key, value) in obj where key != "id" { visit(value, path + "/" + key) }
        } else if let list = item as? [Any] {
          for (i, value) in list.enumerated() { visit(value, path + "/\(i)") }
        } else if item as? String == id.uuidString {
          paths.append(path)
        }
      }
      visit(root, "")
      guard let found else { throw ProjectError("Unknown element") }
      result["result"] = ["element": found, "references": paths.sorted()]
    }
  }
}
