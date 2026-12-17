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
    id, in: d, preview: preview, handle: .segment(0), start: .zero, point: CGPoint(x: 220, y: 24),
    doubleClick: true)
  #expect(inserted.diagrams[0].route(id).points.first?.x == 220)
  let changed = try inserted.editArrow(
    id, in: inserted.diagrams[0],
    preview: Preview(project: inserted, diagram: inserted.diagrams[0]), handle: .vertex(1),
    start: .zero, point: .zero, doubleClick: true)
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
