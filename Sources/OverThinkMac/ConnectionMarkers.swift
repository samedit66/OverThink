import OverThinkCore
import SwiftUI

struct NewRoute {
  let routing: Routing
  let radius: Double
  init(defaults: UserDefaults = .standard) {
    routing = Routing(rawValue: defaults.string(forKey: "newRouting") ?? "") ?? .auto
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
    anchor: OverThinkCore.Anchor? = nil, label: String = "", destination: EventDestination = .end,
    operation: UUID? = nil
  ) throws {
    let next = try project.connecting(
      from, to, kind: kind, label: label, in: diagram,
      destination: destination, operation: operation)
    guard let view = next.diagrams.first(where: { $0.id == diagram }), view.type != .sequence,
      let id = view.relations.last
    else { return try apply(next) }
    let defaults = NewRoute()
    if anchor != nil || defaults.routing != .auto || defaults.radius != 7 {
      try apply(next.changingRoute(id, in: diagram) { defaults.configure(&$0, anchor: anchor) })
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

  func connectionTarget(at p: CGPoint, state: CanvasView) -> UUID? {
    guard note(at: p) == nil, let diagram = state.editor.diagram else { return nil }
    return diagram.nodes.last {
      $0.elementId != state.editor.connectionSource
        && state.preview?.frames[$0.elementId]?.contains(p) == true
    }?.elementId
  }

  func drawMarkers(_ context: CGContext, state: CanvasView) {
    guard movement == nil, !link else { return }
    let editor = state.editor
    context.saveGState()
    defer { context.restoreGState() }
    context.setStrokeColor(NSColor.systemBlue.cgColor)
    context.setLineWidth(2 / state.zoom)
    if let frame = markerFrame(state) {
      let hover = hoverPoint.flatMap { marker(at: $0, frame: frame, zoom: state.zoom) }
      for side in Side.allCases {
        let p = OverThinkCore.Anchor(side).point(in: frame)
        let r = (side == hover ? 6.5 : 4.5) / state.zoom
        context.setFillColor((side == hover ? NSColor.systemBlue : NSColor.white).cgColor)
        context.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        context.drawPath(using: .fillStroke)
      }
    } else if let anchor = editor.markerAnchor, let source = editor.connectionSource,
      let p = hoverPoint, let preview = state.preview
    {
      let target = connectionTarget(at: p, state: state)
      if let target, let frame = preview.frames[target] {
        context.stroke(frame.insetBy(dx: -3 / state.zoom, dy: -3 / state.zoom))
      }
      var route = Route.empty(source)
      NewRoute().configure(&route, anchor: anchor)
      preview.drawConnection(
        in: context, from: source, to: target, cursor: p, route: route,
        kind: .directedAssociation, zoom: state.zoom)
    }
  }

  func markerClick(_ p: CGPoint, state: CanvasView) -> Bool {
    let editor = state.editor
    if let anchor = editor.markerAnchor {
      let source = editor.connectionSource
      let target = connectionTarget(at: p, state: state)
      editor.connectionTool = nil
      if !editor.readOnly, let source, let target, let project = editor.project,
        let diagram = editor.current
      {
        editor.attempt {
          try editor.connect(
            project, from: source, to: target, kind: "directedAssociation",
            diagram: diagram, anchor: anchor)
        }
      }
      needsDisplay = true
      return true
    }
    guard let frame = markerFrame(state), let side = marker(at: p, frame: frame, zoom: state.zoom)
    else { return false }
    editor.connectionTool = "directedAssociation"
    editor.connectionSource = editor.selection
    editor.markerAnchor = OverThinkCore.Anchor(side)
    hoverPoint = p
    needsDisplay = true
    return true
  }
}
