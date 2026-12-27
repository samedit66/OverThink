import OverThinkCore
import SwiftUI

struct NewRoute {
  let routing: Routing
  let radius: Double
  init(defaults: UserDefaults = .standard) {
    routing = Routing(rawValue: defaults.string(forKey: "newRouting") ?? "") ?? .straight
    radius = defaults.object(forKey: "newRadius") as? Double ?? 7
  }
  func configure(_ route: inout Route, anchor: OverThinkCore.Anchor?) {
    route.source = anchor
    if routing != .auto { route.routing = routing }
    if radius != 7 {
      var style = route.overrides ?? Style()
      var arrow = style.arrow ?? ArrowStyle()
      arrow.radius = radius
      style.arrow = arrow
      route.overrides = style
    }
  }
}

extension Editor {
  func connect(
    _ project: Project, from: UUID, to: UUID, kind: String, diagram: UUID,
    anchor: OverThinkCore.Anchor? = nil, targetAnchor: OverThinkCore.Anchor? = nil,
    label: String = "", destination: EventDestination = .end,
    operation: UUID? = nil
  ) throws {
    let next = try project.connecting(
      from, to, kind: kind, label: label, in: diagram,
      destination: destination, operation: operation)
    guard let view = next.diagrams.first(where: { $0.id == diagram }), view.type != .sequence,
      let id = view.relations.last
    else { return try apply(next) }
    let defaults = NewRoute()
    if anchor != nil || targetAnchor != nil || defaults.routing != .auto || defaults.radius != 7 {
      try apply(
        next.changingRoute(id, in: diagram) {
          defaults.configure(&$0, anchor: anchor)
          $0.target = targetAnchor
        })
    } else {
      try apply(next)
    }
    selection = nil
    selectedConnection = id
  }
}

extension Board {
  func markerFrame(_ state: CanvasView) -> CGRect? {
    let editor = state.editor
    guard !editor.readOnly, editor.diagram?.type == .class, editor.connectionTool == nil,
      editor.placement == nil, editor.creation == nil, editor.sectionEdit == nil,
      editor.renaming == nil,
      let id = editor.selection,
      editor.diagram?.nodes.contains(where: { $0.elementId == id }) == true
    else { return nil }
    return state.preview?.frames[id]
  }

  func marker(at p: CGPoint, frame: CGRect, zoom: Double) -> Side? {
    Side.allCases.first { side in
      let q = OverThinkCore.Anchor(side).point(in: frame)
      return hypot(q.x - p.x, q.y - p.y) <= 8 / zoom
    }
  }

  // Include the outer half of each marker, even at the maximum edges of a frame.
  func connectionTarget(at p: CGPoint, state: CanvasView) -> UUID? {
    guard note(at: p) == nil, let diagram = state.editor.diagram else { return nil }
    return diagram.nodes.last { node in
      guard node.elementId != state.editor.connectionSource,
        let frame = state.preview?.frames[node.elementId]
      else { return false }
      let margin = 8 / state.zoom
      guard frame.insetBy(dx: -margin, dy: -margin).contains(p) else { return false }
      return frame.contains(p) || marker(at: p, frame: frame, zoom: state.zoom) != nil
    }?.elementId
  }

  private func endpoints(_ state: CanvasView) -> [ClassEndpoint] {
    let editor = state.editor
    guard let selected = editor.selection,
      let diagram = editor.diagram, let project = editor.project, let preview = state.preview
    else { return [] }
    var result = [ClassEndpoint]()
    for id in diagram.relations {
      guard let pair = project.endpoints(id, in: diagram),
        pair.0 == selected || pair.1 == selected, let points = preview.handles(id)
      else { continue }
      if pair.0 == selected, let p = points.first {
        result.append(ClassEndpoint(id: id, node: selected, source: true, point: p))
      }
      if pair.1 == selected, let p = points.last {
        result.append(ClassEndpoint(id: id, node: selected, source: false, point: p))
      }
    }
    return result
  }

  func drawMarkers(_ context: CGContext, state: CanvasView) {
    let editor = state.editor
    guard movement == nil, !link, !editor.readOnly, editor.diagram?.type == .class,
      let preview = state.preview
    else { return }
    context.saveGState()
    defer { context.restoreGState() }
    let blue = NSColor.systemBlue.cgColor
    context.setStrokeColor(blue)
    context.setLineWidth(2 / state.zoom)
    var frame = markerFrame(state)
    if let tool = editor.connectionTool, let kind = Relation.Kind(rawValue: tool),
      let p = hoverPoint
    {
      let target = connectionTarget(at: p, state: state)
      frame = target.flatMap { preview.frames[$0] }
      if let source = editor.connectionSource {
        if let frame { context.stroke(frame.insetBy(dx: -3 / state.zoom, dy: -3 / state.zoom)) }
        var route = Route.empty(source)
        NewRoute().configure(&route, anchor: editor.markerAnchor)
        if let frame, let side = marker(at: p, frame: frame, zoom: state.zoom) {
          route.target = OverThinkCore.Anchor(side)
        }
        preview.drawConnection(
          in: context, from: source, to: target, cursor: p, route: route,
          kind: kind, zoom: state.zoom)
      }
    }
    guard let frame else { return }
    func dot(_ p: CGPoint, _ radius: CGFloat, _ color: CGColor) {
      let r = radius / state.zoom
      context.setFillColor(color)
      context.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
      context.drawPath(using: .fillStroke)
    }
    let hover = hoverPoint.flatMap { marker(at: $0, frame: frame, zoom: state.zoom) }
    context.setStrokeColor(NSColor(Brand.paper).cgColor)
    for side in Side.allCases {
      dot(
        OverThinkCore.Anchor(side).point(in: frame), side == hover ? 7 : 6,
        side == hover ? blue : NSColor(Brand.violet).cgColor)
    }
    if editor.connectionTool == nil {
      let accent = NSColor(Brand.violet).cgColor
      context.setStrokeColor(accent)
      for end in endpoints(state) {
        if end.id == movingEndpoint?.id && end.source == movingEndpoint?.source,
          let p = hoverPoint
        {
          if dragPreview == nil { context.strokeLineSegments(between: [end.point, p]) }
          continue
        }
        dot(end.point, 4, accent)
      }
    }
  }

  func markerClick(_ p: CGPoint, state: CanvasView) -> Bool {
    let editor = state.editor
    guard !editor.readOnly, let diagram = editor.diagram, diagram.type == .class else {
      return false
    }
    if let kind = editor.connectionTool {
      guard let target = connectionTarget(at: p, state: state),
        let frame = state.preview?.frames[target]
      else {
        if editor.markerAnchor == nil { return false }
        editor.connectionTool = nil
        needsDisplay = true
        return true
      }
      let pin = marker(at: p, frame: frame, zoom: state.zoom).map { OverThinkCore.Anchor($0) }
      if let source = editor.connectionSource, let project = editor.project {
        let start = editor.markerAnchor
        editor.connectionTool = nil
        editor.attempt {
          try editor.connect(
            project, from: source, to: target, kind: kind,
            diagram: diagram.id, anchor: start, targetAnchor: pin)
        }
      } else {
        editor.selection = target
        editor.connectionSource = target
        editor.markerAnchor = pin
      }
      hoverPoint = p
      needsDisplay = true
      return true
    }
    guard let frame = markerFrame(state) else { return false }
    if let end = endpoints(state).last(where: {
      hypot($0.point.x - p.x, $0.point.y - p.y) <= 7 / state.zoom
    }) {
      movingEndpoint = end
      dragRevision = editor.revision
      dragDiagram = diagram.id
      hoverPoint = p
      return true
    }
    return startQuickLink(at: p, frame: frame, state: state)
  }

  private func startQuickLink(at p: CGPoint, frame: CGRect, state: CanvasView) -> Bool {
    guard let side = marker(at: p, frame: frame, zoom: state.zoom) else { return false }
    let editor = state.editor
    editor.connectionTool = "directedAssociation"
    editor.connectionSource = editor.selection
    editor.markerAnchor = OverThinkCore.Anchor(side)
    hoverPoint = p
    needsDisplay = true
    return true
  }

  func moveEndpoint(_ end: ClassEndpoint, to p: CGPoint, state: CanvasView, commit: Bool) {
    let editor = state.editor
    guard dragRevision == editor.revision, dragDiagram == editor.current,
      editor.selection == end.node, let frame = markerFrame(state), let diagram = editor.diagram,
      let project = editor.project
    else { return }
    let previous = hoverPoint
    hoverPoint = p
    needsDisplay = true
    if !end.dragged && hypot(p.x - end.point.x, p.y - end.point.y) < 8 / state.zoom {
      if commit { _ = startQuickLink(at: end.point, frame: frame, state: state) }
      return
    }
    movingEndpoint?.dragged = true
    guard let side = marker(at: p, frame: frame, zoom: state.zoom),
      OverThinkCore.Anchor(side).point(in: frame) != end.point
    else {
      dragPreview = nil
      return
    }
    if !commit, dragPreview != nil, let previous,
      marker(at: previous, frame: frame, zoom: state.zoom) == side
    {
      return
    }
    func updated(_ value: Project) throws -> Project {
      try value.changingRoute(end.id, in: diagram.id) {
        if end.source {
          $0.source = OverThinkCore.Anchor(side)
        } else {
          $0.target = OverThinkCore.Anchor(side)
        }
      }
    }
    if commit {
      editor.edit(updated)
    } else if let draft = try? updated(project),
      let view = draft.diagrams.first(where: { $0.id == diagram.id })
    {
      dragPreview = try? OverThinkCore.Preview(
        project: draft, diagram: view, palette: editor.canvasPalette)
    }
  }
}

struct ClassEndpoint {
  let id, node: UUID
  let source: Bool
  let point: CGPoint
  var dragged = false
}
