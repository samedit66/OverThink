import Foundation

/// All positions and bends are relative to the same snapshot, including on mouse-up.
package struct CanvasMove {
  package let ids: Set<UUID>
  package let delta: CGSize
  let base: Preview

  package init(_ ids: Set<UUID>, by delta: CGSize, from base: Preview) {
    self.ids = ids
    self.delta = delta
    self.base = base
  }

  private func translated(_ diagram: Diagram, project: Project) -> Diagram {
    var view = diagram
    // Freeze implicit positions so neighbours don't reflow around the moving group.
    let movesElements = ids.contains { base.frames[$0] != nil }
    for i in view.nodes.indices where movesElements {
      let id = view.nodes[i].elementId
      guard let frame = base.frames[id] else { continue }
      let moved = ids.contains(id)
      if moved || view.nodes[i].x == nil {
        view.nodes[i].x = frame.minX + (moved ? delta.width : 0)
        view.nodes[i].y = frame.minY + (moved ? delta.height : 0)
        if moved { view.nodes[i].pinned = true }
      }
    }
    if movesElements, var sequence = view.sequence {
      for i in sequence.participants.indices {
        let id = sequence.participants[i].id
        if let frame = base.frames[id] {
          sequence.participants[i].x = frame.minX + (ids.contains(id) ? delta.width : 0)
        }
      }
      view.sequence = sequence
    }
    for (i, note) in (diagram.notes ?? []).enumerated() where ids.contains(note.id) {
      guard let frame = base.noteFrames[note.id] else { continue }
      let anchor = note.anchorId.flatMap { base.frames[$0]?.origin } ?? .zero
      let follows = note.anchorId.map(ids.contains) == true
      view.notes?[i].x = frame.minX - anchor.x + (follows ? 0 : delta.width)
      view.notes?[i].y =
        frame.minY - anchor.y + (follows && view.sequence == nil ? 0 : delta.height)
    }
    for (i, route) in (diagram.routes ?? []).enumerated() where !route.points.isEmpty {
      let id = route.relationId
      guard let from = project.relations[id]?.from ?? project.links[id]?.from,
        let to = project.relations[id]?.to ?? project.links[id]?.to,
        ids.contains(from), ids.contains(to)
      else { continue }
      view.routes?[i].points = route.points.map {
        Route.Point(x: $0.x + delta.width, y: $0.y + delta.height)
      }
    }
    return view
  }

  package func preview(in diagram: Diagram, project: Project) throws -> Preview {
    try Preview(
      project: project, diagram: translated(diagram, project: project),
      margin: 32, palette: base.canvasPalette, expansion: nil, move: self)
  }

  package func apply(to project: Project, in diagram: UUID) throws -> Project {
    try project.modifying(diagram) { view, model in
      view = translated(view, project: project)
      let containers = view.orderedContainers
      for i in view.nodes.indices where ids.contains(view.nodes[i].elementId) {
        let id = view.nodes[i].elementId
        guard project.subjects[id]?.actor != true, let frame = base.frames[id] else { continue }
        let origin = frame.offsetBy(dx: delta.width, dy: delta.height).origin
        let owner = containers.last {
          $0.collapsed != true && base.containerFrames[$0.id]?.contains(origin) == true
        }
        if view.nodes[i].container != owner?.id {
          view.nodes[i].container = owner?.id
          if let j = model.classes.firstIndex(where: { $0.id == id }) {
            model.assign(owner, to: j)
          }
        }
      }
    }
  }

  // Reuse the chosen corridor while dragging. Only the final layout searches for detours.
  func path(_ id: UUID, from: UUID, to: UUID) -> [CGPoint]? {
    guard var path = base.handles(id), path.count >= 2 else { return nil }
    let source = ids.contains(from)
    let target = ids.contains(to)
    if !source && !target { return path }
    let last = path.count - 1
    for i in path.indices {
      let t = CGFloat(i) / CGFloat(last)
      let weight = source && target ? 1 : source ? 1 - t : t
      path[i].x += delta.width * weight
      path[i].y += delta.height * weight
    }
    return path
  }
}
