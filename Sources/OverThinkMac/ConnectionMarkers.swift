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
    let next: Project
    if kind == Relation.Kind.directedAssociation.rawValue {
      next = try project.addingClassArrow(from: from, to: to, in: diagram)
    } else if project.diagrams.first(where: { $0.id == diagram })?.type == .useCase,
      let type = UseLink.Kind(rawValue: kind)
    {
      next = try project.addingUseCaseArrow(from: from, to: to, kind: type, in: diagram)
    } else {
      next = try project.connecting(
        from, to, kind: kind, label: label, in: diagram,
        destination: destination, operation: operation)
    }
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
  func connectionFrame(_ id: UUID, state: CanvasView) -> CGRect? {
    guard let rect = state.preview?.frames[id] else { return nil }
    return state.editor.project?.connectionFrame(rect, for: id) ?? rect
  }

  func markerFrame(_ state: CanvasView) -> CGRect? {
    let editor = state.editor
    guard !editor.readOnly, editor.diagram?.type != .sequence, editor.connectionTool == nil,
      editor.placement == nil, editor.creation == nil, editor.sectionEdit == nil,
      editor.renaming == nil,
      let id = editor.selection, editor.project?.subjects[id]?.activity != .final,
      editor.diagram?.nodes.contains(where: { $0.elementId == id }) == true
    else { return nil }
    return connectionFrame(id, state: state)
  }

  func marker(at p: CGPoint, frame: CGRect, zoom: Double) -> Side? {
    Side.allCases.min { a, b in
      let x = OverThinkCore.Anchor(a).point(in: frame)
      let y = OverThinkCore.Anchor(b).point(in: frame)
      return hypot(x.x - p.x, x.y - p.y) < hypot(y.x - p.x, y.y - p.y)
    }.flatMap { side in
      let q = OverThinkCore.Anchor(side).point(in: frame)
      return hypot(q.x - p.x, q.y - p.y) <= 9 / zoom ? side : nil
    }
  }

  // Include the outer half of each marker, even at the maximum edges of a frame.
  func connectionTarget(at p: CGPoint, state: CanvasView) -> UUID? {
    guard note(at: p) == nil, let diagram = state.editor.diagram else { return nil }
    if diagram.type == .sequence {
      let header = state.preview?.frames.first { $0.value.contains(p) }?.key
      guard let id = header ?? lifeline(at: p, state: state), quickKind(to: id, state: state) != nil
      else { return nil }
      return id
    }
    return diagram.nodes.last { node in
      let id = node.elementId
      guard id != state.editor.connectionSource, let frame = state.preview?.frames[id],
        frame.insetBy(dx: -9 / state.zoom, dy: -9 / state.zoom).contains(p),
        let outline = connectionFrame(id, state: state)
      else { return false }
      if marker(at: p, frame: outline, zoom: state.zoom) == nil {
        guard frame.contains(p) else { return false }
        let subject = state.editor.project?.subjects[id]
        let u = abs(p.x - frame.midX) / frame.width
        let v = abs(p.y - frame.midY) / frame.height
        if subject?.ellipse == true && hypot(u, v) > 0.5 { return false }
        if subject?.diamond == true && u + v > 0.5 { return false }
      }
      return state.editor.quickLink == nil || quickKind(to: id, state: state) != nil
    }?.elementId
  }

  private func endpoints(_ state: CanvasView) -> [ClassEndpoint] {
    let editor = state.editor
    guard editor.diagram?.type == .class, let selected = editor.selection,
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

  func highlightNode(_ id: UUID, frame: CGRect, in context: CGContext, state: CanvasView) {
    let item = state.editor.project?.subjects[id]
    context.setLineWidth(2.5 / state.zoom)
    if item?.ellipse == true {
      context.strokeEllipse(in: frame)
    } else if item?.diamond == true {
      context.addLines(between: Side.allCases.map { OverThinkCore.Anchor($0).point(in: frame) })
      context.closePath()
      context.strokePath()
    } else if item?.actor == true && item?.rectangle != true {
      context.stroke(frame.insetBy(dx: -4 / state.zoom, dy: -4 / state.zoom))
    } else {
      let radius: CGFloat = item?.activity == .action ? 16 : 10
      context.addPath(
        CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
      context.strokePath()
    }
  }

  func drawMarkers(_ context: CGContext, state: CanvasView) {
    let editor = state.editor
    guard movement == nil, !link, !editor.readOnly, let project = editor.project,
      let preview = state.preview
    else { return }
    context.saveGState()
    defer { context.restoreGState() }
    let accent = NSColor(Brand.violet).cgColor
    context.setStrokeColor(accent)
    context.setLineWidth(2 / state.zoom)
    func dot(_ p: CGPoint, _ radius: CGFloat, _ color: CGColor) {
      let r = radius / state.zoom
      context.setFillColor(color)
      context.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
      context.drawPath(using: .fillStroke)
    }
    var frame = markerFrame(state)
    if let tool = editor.connectionTool, let p = hoverPoint,
      editor.quickLink != nil || editor.diagram?.type == .class
    {
      let target = connectionTarget(at: p, state: state)
      frame = target.flatMap { connectionFrame($0, state: state) }
      if let source = editor.connectionSource {
        let raw = target.flatMap { quickKind(to: $0, state: state) } ?? tool
        let kind =
          Relation.Kind(rawValue: raw)
          ?? (["include", "extend", "reply"].contains(raw) ? .dependency : .directedAssociation)
        if let target, let bounds = preview.frames[target] {
          highlightNode(target, frame: bounds, in: context, state: state)
          context.setLineWidth(2 / state.zoom)
        }
        var route = Route.empty(source)
        NewRoute().configure(&route, anchor: editor.markerAnchor)
        route.target = target.flatMap { targetPin($0, at: p, state: state) }
        let y =
          raw == "reply" ? editor.quickLink?.activation?.frame.maxY : editor.quickLink?.messageY
        preview.drawConnection(
          in: context, from: source, to: target, cursor: p, route: route,
          kind: kind, zoom: state.zoom, project: project, messageY: y,
          activation: editor.quickLink?.activation,
          autoActivate: editor.diagram?.sequence?.autoActivate == true)
        if hoverProgress > 0, let frame, hoverTarget == target,
          let center = y.map({ CGPoint(x: frame.midX, y: $0) }) ?? route.target?.point(in: frame)
        {
          context.setStrokeColor(accent)
          context.addArc(
            center: center, radius: 11 / state.zoom, startAngle: -.pi / 2,
            endAngle: -.pi / 2 + 2 * .pi * hoverProgress, clockwise: false)
          context.strokePath()
        }
        context.setStrokeColor(NSColor(Brand.paper).cgColor)
        if let y {
          if editor.quickLink?.activation != nil { return }
          if let start = preview.frames[source] { dot(CGPoint(x: start.midX, y: y), 5, accent) }
          if let frame { dot(CGPoint(x: frame.midX, y: y), 6, accent) }
          return
        }
        if let anchor = editor.markerAnchor, let start = connectionFrame(source, state: state) {
          dot(anchor.point(in: start), 6, accent)
        }
      }
    } else if editor.diagram?.type == .sequence, editor.connectionTool == nil,
      editor.placement == nil,
      let point = hoverPoint, let id = lifeline(at: point, state: state),
      let rect = preview.frames[id]
    {
      context.setStrokeColor(NSColor(Brand.paper).cgColor)
      if preview.activation(at: point, tolerance: 3 / state.zoom) == nil {
        dot(CGPoint(x: rect.midX, y: point.y), 6, accent)
      }
      return
    }
    guard let frame else { return }
    let hover = hoverPoint.flatMap { marker(at: $0, frame: frame, zoom: state.zoom) }
    context.setStrokeColor(NSColor(Brand.paper).cgColor)
    for side in Side.allCases {
      dot(
        OverThinkCore.Anchor(side).point(in: frame), side == hover ? 7 : 6,
        accent)
    }
    if editor.connectionTool == nil {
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
    guard !editor.readOnly, let diagram = editor.diagram else { return false }
    if editor.quickLink != nil {
      finishQuickLink(at: p, state: state)
      return true
    }
    if diagram.type == .sequence, editor.connectionTool == nil, editor.placement == nil,
      editor.creation == nil, editor.renaming == nil, note(at: p) == nil
    {
      if let bar = state.preview?.activations.last(where: {
        $0.adjustable && abs(p.x - $0.frame.midX) <= 9 / state.zoom
          && abs(p.y - $0.frame.maxY) <= 5 / state.zoom
      }) {
        activationResize = ActivationResize(
          bar: bar, point: p, diagram: diagram.id, revision: editor.revision)
        return true
      }
      guard let id = lifeline(at: p, state: state) else { return false }
      beginQuickLink(id, at: p, side: nil, state: state)
      return true
    }
    if let kind = editor.connectionTool {
      guard diagram.type == .class else { return false }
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
    guard let id = state.editor.selection else { return false }
    beginQuickLink(id, at: p, side: side, state: state)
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
    // A drag to another side of this card repositions its existing endpoint.
    // Leaving the card from a shared marker starts a new connection.
    if !frame.insetBy(dx: -12 / state.zoom, dy: -12 / state.zoom).contains(p),
      let side = marker(at: end.point, frame: frame, zoom: state.zoom)
    {
      movingEndpoint = nil
      dragPreview = nil
      beginQuickLink(end.node, at: end.point, side: side, state: state)
      updateMarkerDrag(p, state: state)
      if commit { finishQuickLink(at: p, state: state) }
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
