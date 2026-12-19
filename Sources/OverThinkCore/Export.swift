import Foundation

extension Project {
  public func export(
    _ diagram: Diagram, format: String, selection: UUID? = nil, margin: Double = 32,
    scale: Double = 2, transparent: Bool = false
  ) throws -> (
    data: Data, warnings: [String]
  ) {
    let view = try exportDiagram(diagram, selection: selection)
    if ["puml", "mmd", "mermaid"].contains(format) { return try textExport(view, format: format) }
    let preview = try Preview(project: self, diagram: view, margin: margin)
    return (
      try preview.render(format: format, transparent: transparent, scale: scale), preview.warnings
    )
  }

  package func exportDiagram(_ diagram: Diagram, selection: UUID?) throws -> Diagram {
    var view = diagram
    if let selection {
      guard
        diagram.containers?.contains(where: { $0.id == selection }) == true
          || elements(in: diagram).contains(where: { $0.id == selection })
      else {
        throw ProjectError("Unknown selection")
      }
      let subtree = diagram.descendants(of: selection)
      view.containers?.removeAll { !subtree.contains($0.id) }
      if let index = view.containers?.firstIndex(where: { $0.id == selection }) {
        view.containers?[index].parentId = nil
      }
      view.nodes.removeAll {
        $0.elementId != selection && $0.container.map(subtree.contains) != true
      }
      if view.containers?.isEmpty != false, !view.nodes.isEmpty { view.nodes[0].container = nil }
      let visible = Set(view.nodes.map(\.elementId))
      view.relations.removeAll { id in
        if let edge = relations[id] {
          return !visible.contains(edge.from) || !visible.contains(edge.to)
        }
        if let edge = links[id] {
          return !visible.contains(edge.from) || !visible.contains(edge.to)
        }
        return true
      }
      let kept = Set(view.relations)
      view.routes?.removeAll { !kept.contains($0.relationId) }
      view.notes = nil
      view.sequence?.participants.removeAll { $0.id != selection }
      view.sequence?.events = []
    }
    return view
  }

  /// Use UUIDs as filenames. Diagram names may repeat or contain path separators.
  public func exportAll(
    to directory: URL, format: String, margin: Double = 32, scale: Double = 2,
    transparent: Bool = false
  ) throws -> [String] {
    guard ["puml", "mmd", "mermaid", "png", "pdf", "svg"].contains(format) else {
      throw ProjectError("Unsupported export format")
    }
    guard !diagrams.isEmpty else { throw ProjectError("No diagrams") }
    let fm = FileManager.default
    let stage = directory.deletingLastPathComponent().appending(path: ".overthink-\(UUID())")
    try fm.createDirectory(at: stage, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: stage) }
    var warnings = [String]()
    for diagram in diagrams {
      let result = try export(
        diagram, format: format, margin: margin, scale: scale, transparent: transparent)
      let name = diagram.id.uuidString + "." + (format == "mermaid" ? "mmd" : format)
      try result.data.write(to: stage.appending(path: name), options: .withoutOverwriting)
      warnings += result.warnings.map { "\(diagram.name): \($0)" }
    }
    try fm.moveItem(at: stage, to: directory)
    return warnings
  }
}
