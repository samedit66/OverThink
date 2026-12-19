import Foundation
import Testing

@testable import OverThinkCore

private func graph() throws -> Project {
  var p = try Project.empty().addingDiagram("Test", kind: .class)
  let d = p.diagrams[0].id
  p = try p.adding("A", kind: "class", in: d, at: .zero).adding(
    "B", kind: "class", in: d, at: CGPoint(x: 460, y: 210))
  let nodes = p.diagrams[0].nodes
  return try p.connecting(
    nodes[0].elementId, nodes[1].elementId, kind: "dependency", label: "", in: d)
}

@Test func umlAndFreeArrowheads() throws {
  var a = ArrowStyle()
  a.start = .cross
  a.end = .bar
  a.pattern = .dotted
  #expect(a.resolved(.dependency).pattern == .dashed)
  #expect(a.resolved(.composition).start == .solidDiamond)
  #expect(a.resolved(.realization).end == .triangle)
  #expect(a.resolved(.association).end == .plain)
  a.free = true
  #expect(a.resolved(.dependency).end == .bar)
  var p = try graph()
  let d = p.diagrams[0]
  let id = d.relations[0]
  for type in ArrowHead.allCases {
    a.start = type
    a.end = type
    var style = Style(stroke: "#336699")
    style.arrow = a
    p = try p.applying(Appearance(local: style), to: id, in: d.id)
    let preview = try Preview(project: p, diagram: p.diagrams[0])
    let points = try #require(preview.connectionPoints(id))
    #expect(preview.relations(at: points[0], tolerance: 2).contains(id))
    #expect(String(decoding: try preview.render(format: "svg"), as: UTF8.self).contains("#336699"))
  }
}

@Test func sharedLineStyleAndValidation() throws {
  let p = try graph()
  let d = p.diagrams[0]
  let id = d.relations[0]
  var base = Style()
  var local = Style()
  base.arrow = ArrowStyle()
  base.arrow?.free = true
  base.arrow?.pattern = .dashDot
  local.arrow = ArrowStyle()
  local.arrow?.width = 20
  let value = try p.savingStyle(base, named: "Shared").applying(
    Appearance(name: "Shared", local: local), to: id, in: d.id)
  let result = value.diagrams[0].route(id).resolved(value)
  #expect(result?.arrow?.width == 20)
  #expect(result?.arrow?.pattern == .dashDot)
  base.arrow?.headFill = "#123"
  #expect(throws: ProjectError.self) { try p.savingStyle(base, named: "Bad") }
  #expect(throws: ProjectError.self) {
    try p.changingRoute(id, in: d.id) { $0.source = Anchor(.right, 1.1) }
  }
  #expect(throws: ProjectError.self) { try p.changingLabel(id, in: d.id) { $0.size = 0 } }
}

@Test func routingModesAndReversal() throws {
  let p = try graph()
  let d = p.diagrams[0]
  let id = d.relations[0]
  for mode in Routing.allCases {
    let v = try p.changingRoute(id, in: d.id) { r in
      r.routing = mode
      r.source = Anchor(.right, 0.25)
      r.target = Anchor(.left, 0.75)
    }.changingLabel(id, in: d.id) {
      $0.title = "test & title"
      $0.position = 0.25
      $0.aligned = true
    }
    let preview = try Preview(project: v, diagram: v.diagrams[0])
    let path = try #require(preview.connectionPoints(id))
    if mode == .bezier { #expect(path.count == 49) }
    if mode == .straight { #expect(path.count == 2) }
    if mode == .rounded { #expect(path.count > 4) }
    #expect(preview.labelFrame(id) != nil)
    #expect(
      String(decoding: try preview.render(format: "svg"), as: UTF8.self).contains(
        "test &amp; title"))
    let pair = try #require(v.endpoints(id, in: d))
    let reversed = try v.reconnecting(id, in: d.id, from: pair.1, to: pair.0, reverse: true)
    #expect(reversed.diagrams[0].route(id).source?.side == .left)
    #expect(reversed.diagrams[0].route(id).label?.position == 0.75)
    let bytes = try reversed.encoded()
    #expect(try Project(data: bytes).encoded() == bytes)
  }
}

@Test func dragAndResetGeometry() throws {
  let p = try graph()
  let d = p.diagrams[0]
  let id = d.relations[0]
  let preview = try Preview(project: p, diagram: d)
  let inserted = try p.editArrow(
    id, in: d, preview: preview, handle: .insertBend(0), start: .zero, point: CGPoint(x: 220, y: 24)
  )
  #expect(inserted.diagrams[0].route(id).points.first?.x == 220)
  let changed = try inserted.editArrow(
    id, in: inserted.diagrams[0],
    preview: Preview(project: inserted, diagram: inserted.diagrams[0]), handle: .removeBend(1),
    start: .zero, point: .zero)
  #expect(
    changed.diagrams[0].route(id).points.count == inserted.diagrams[0].route(id).points.count - 1)
  let moved = try p.editArrow(
    id, in: d, preview: preview, handle: .label, start: .zero, point: CGPoint(x: 50, y: -25))
  #expect(moved.diagrams[0].route(id).label?.dy == -25)
  let bounds = CGRect(x: 0, y: 0, width: 400, height: 120)
  #expect(Anchor(.right, 0.25).point(in: bounds) == CGPoint(x: 400, y: 30))
}

@Test func lineBridgesAndGaps() {
  var scene = Scene()
  scene.arrowPaths[UUID()] = [CGPoint(x: 60, y: 0), CGPoint(x: 60, y: 90)]
  let path = [CGPoint(x: 0, y: 40), CGPoint(x: 120, y: 40)]
  #expect(scene.crossingPaths(path, .normal) == [path])
  #expect(scene.crossingPaths(path, .gap).count == 2)
  #expect(scene.crossingPaths(path, .bridge)[0].contains { $0.y < 40 })
}

@Test func labelFollowsClickAndRetainsPosition() throws {
  let project = try graph()
  let diagram = project.diagrams[0]
  let id = diagram.relations[0]
  for mode in [Routing.straight, .rounded, .bezier] {
    let base = try project.changingRoute(id, in: diagram.id) { $0.routing = mode }
    let before = try Preview(project: base, diagram: base.diagrams[0])
    let path = try #require(before.connectionPoints(id))
    let point = path[0].blend(path[1], 0.75)
    let fraction = try #require(before.labelPosition(id, at: point))
    let result = try base.captioning(id, in: diagram.id, title: "uses", position: fraction)
    let after = try Preview(project: result, diagram: result.diagrams[0])
    let frame = try #require(after.labelFrame(id))
    #expect(abs(frame.midX - point.x) < 0.01)
    #expect(abs(frame.midY - point.y) < 0.01)
    #expect(after.handles(id) == before.handles(id))
    #expect(after.arrowHandle(id, at: point, tolerance: 8, zoom: 1) == .label)
    let moved = try result.editArrow(
      id, in: result.diagrams[0], preview: after, handle: .label, start: .zero,
      point: CGPoint(x: 23, y: 32))
    let renamed = try moved.captioning(id, in: diagram.id, title: "references", position: 0.9)
    let label = try #require(renamed.diagrams[0].route(id).label)
    #expect(label.position == fraction)
    #expect(label.dx == 23 && label.dy == 32)
    let removed = try renamed.captioning(id, in: diagram.id, title: "")
    #expect(try Preview(project: removed, diagram: removed.diagrams[0]).labelFrame(id) == nil)
    #expect(removed.diagrams[0].route(id).routing == mode)
  }
}

@Test func midpointInsertsOneBendAndSegmentDragMovesSpan() throws {
  let project = try graph()
  let d = project.diagrams[0]
  let id = d.relations[0]
  let p = try project.changingRoute(id, in: d.id) { $0.routing = .straight }
  let view = p.diagrams[0]
  let preview = try Preview(project: p, diagram: view)
  let center = try #require(preview.bendMarkers(id, zoom: 1).first?.1)
  let target = try #require(preview.arrowHandle(id, at: center, tolerance: 8, zoom: 1))
  #expect(target == .insertBend(0))
  #expect(preview.bendMarkers(id, zoom: 0.01).isEmpty)
  let labeled = try p.captioning(id, in: d.id, title: "owns", position: 0.5)
  let withLabel = try Preview(project: labeled, diagram: labeled.diagrams[0])
  let shiftedMarker = try #require(withLabel.bendMarkers(id, zoom: 1).first?.1)
  #expect(withLabel.arrowHandle(id, at: center, tolerance: 8, zoom: 1) == .label)
  #expect(withLabel.arrowHandle(id, at: shiftedMarker, tolerance: 8, zoom: 1) == .insertBend(0))
  let point = CGPoint(x: center.x, y: center.y + 60)
  let bend = try p.editArrow(
    id, in: view, preview: preview, handle: target, start: center, point: point)
  #expect(bend.diagrams[0].route(id).points.count == 1)
  let shifted = try p.editArrow(
    id, in: view, preview: preview, handle: .segment(0), start: center, point: point)
  #expect(shifted.diagrams[0].route(id).points.count == 2)
}

@Test func clearUseCaseCaptionKeepsInclude() throws {
  var p = try Project.empty().addingDiagram("Demo", kind: .useCase)
  let d = p.diagrams[0].id
  p = try p.adding("Pay", kind: "useCase", in: d).adding("Confirm", kind: "useCase", in: d)
  let nodes = p.diagrams[0].nodes
  p = try p.connecting(nodes[0].elementId, nodes[1].elementId, kind: "include", label: "", in: d)
  let id = p.diagrams[0].relations[0]
  p = try p.captioning(id, in: d, title: "verify", position: 0.35)
  p = try p.captioning(id, in: d, title: "")
  let svg = try p.export(p.diagrams[0], format: "svg").data
  let text = String(decoding: svg, as: UTF8.self)
  #expect(text.contains("«include»"))
  #expect(!text.contains("verify"))
}

@Test func dragUsesFinalGeometryForEveryRoutingMode() throws {
  let project = try graph()
  let diagram = project.diagrams[0]
  let id = diagram.relations[0]
  for mode in Routing.allCases {
    let p = try project.changingRoute(id, in: diagram.id) { $0.routing = mode }
    let d = p.diagrams[0]
    let base = try Preview(project: p, diagram: d)
    for dx in [-620.0, -235, 115] {
      let move = CanvasMove([d.nodes[1].elementId], by: CGSize(width: dx, height: 153), from: base)
      let live = try move.preview(in: d, project: p)
      let changed = try move.apply(to: p, in: d.id)
      let final = try Preview(project: changed, diagram: changed.diagrams[0])
      #expect(live.connectionPoints(id) == final.connectionPoints(id))
    }
  }
}

@Test func anchoredRouteAvoidsClassDuringDrag() throws {
  let p = try graph()
  let d = p.diagrams[0]
  let id = d.relations[0]
  let project = try p.adding("Obstacle", kind: "class", in: d.id, at: CGPoint(x: 230, y: 0))
    .changingRoute(id, in: d.id) {
      $0.source = Anchor(.right)
      $0.routing = .orthogonal
    }
  let view = project.diagrams[0]
  let base = try Preview(project: project, diagram: view)
  let move = CanvasMove([d.nodes[1].elementId], by: CGSize(width: 100, height: -210), from: base)
  let live = try move.preview(in: view, project: project)
  let points = try #require(live.connectionPoints(id))
  let a = try #require(live.frames[d.nodes[0].elementId])
  let obstacle = try #require(live.frames[view.nodes[2].elementId])
  #expect(points.first == Anchor(.right).point(in: a))
  #expect(points.count > 2)
  for (p, q) in zip(points, points.dropFirst()) {
    #expect(p.x == q.x || p.y == q.y)
    let segment = CGRect(
      x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
    #expect(!obstacle.intersects(segment.insetBy(dx: -0.5, dy: -0.5)))
  }
}

@Test func markerPrefersNearSideOfTarget() throws {
  let a = CGRect(x: 0, y: 0, width: 176, height: 102)
  let b = CGRect(x: 500, y: 120, width: 176, height: 102)
  let path = OrthogonalSearch(obstacles: [a, b], existing: [], labels: [])
    .path(from: a, to: b, limit: .infinity, source: Anchor(.right))
  #expect(path?.last == Anchor(.left).point(in: b))
}
