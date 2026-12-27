import Foundation
import Testing

@testable import OverThinkCore

private func example() throws -> Project {
  var p = try Project.empty().addingDiagram("Tree", kind: .class)
  let d = p.diagrams[0].id
  for name in ["Base", "Child", "Local", "Outside"] { p = try p.adding(name, kind: "class", in: d) }
  let ids = p.diagrams[0].nodes.map(\.elementId)
  return try p.scoped(ids[0], package: "app.core", enclosing: nil)
    .scoped(ids[1], package: "app.core", enclosing: nil)
    .scoped(ids[2], package: nil, enclosing: ids[1])
    .connecting(ids[1], ids[0], kind: "generalization", label: "", in: d)
    .connecting(ids[2], ids[3], kind: "dependency", label: "", in: d)
}

@Test func layeredPackagesAreStable() throws {
  let p = try example().groupedByPackage(nil).laidOut(nil, mode: .automatic)
  let d = p.diagrams[0]
  let ids = d.nodes.map(\.elementId)
  let v = try Preview(project: p, diagram: d)
  let outer = try #require(d.containers?.first)
  let inner = try #require(d.containers?.last)
  #expect(inner.parentId == outer.id)
  #expect(outer.rect.contains(inner.rect))
  #expect(d.nodes[2].container == inner.id)
  let base = try #require(v.frames[ids[0]])
  let child = try #require(v.frames[ids[1]])
  #expect(inner.rect.contains(base))
  #expect(v.packageAtCenter(of: base, in: d)?.id == inner.id)
  #expect(base.maxY < child.minY)
  #expect(try p.encoded() == p.groupedByPackage(nil).laidOut(nil, mode: .automatic).encoded())
  let moved = try p.positioned(outer.id, in: d.id, at: CGPoint(x: outer.x + 50, y: outer.y + 40))
  #expect(moved.diagrams[0].containers?.last?.x == inner.x + 50)
  #expect(moved.diagrams[0].nodes[0].y == Double(base.minY) + 40)
  let renamed = try p.renamed(outer.id, to: "domain")
  #expect(renamed.classes[ids[0]]?.package == "domain.core")
  let export = try p.export(d, format: "puml", selection: outer.id)
  let text = String(decoding: export.data, as: UTF8.self)
  #expect(text.contains("package \"core\"") && text.contains("Child") && !text.contains("Outside"))
}

@Test func foldingRedirectsExternalEdges() throws {
  let p = try example().groupedByPackage(nil).laidOut(nil, mode: .automatic)
  let outer = try #require(p.diagrams[0].containers?.first)
  let folded = try p.folding(outer.id, collapsed: true)
  let d = folded.diagrams[0]
  let v = try Preview(project: folded, diagram: d)
  #expect(v.frames.count == 1)
  #expect(v.containerFrames.count == 1)
  #expect(v.handles(d.relations[0]) == nil)
  let path = try #require(v.handles(d.relations[1]))
  #expect(outer.foldedFrame.insetBy(dx: -1, dy: -1).contains(path[0]))
  let expanded = try folded.folding(outer.id, collapsed: false)
  #expect(expanded.diagrams[0].nodes.map(\.x) == p.diagrams[0].nodes.map(\.x))
  #expect(try Preview(project: expanded, diagram: expanded.diagrams[0]).frames.count == 4)
}

@Test func nestingAndCycles() throws {
  let p = try example()
  let ids = p.diagrams[0].nodes.map(\.elementId)
  #expect(throws: ProjectError.self) { try p.scoped(ids[1], package: nil, enclosing: ids[2]) }
  var doc = p.document
  let innerPackage = doc.model.packages?[1].id
  doc.model.packages?[0].parentId = innerPackage
  #expect(throws: ProjectError.self) { try Project(document: doc) }
  var grouped = try p.groupedByPackage(nil).document
  let child = grouped.diagrams[0].containers?[1].id
  grouped.diagrams[0].containers?[0].parentId = child
  #expect(throws: ProjectError.self) { try Project(document: grouped) }
  let local = try #require(p.classes[ids[2]])
  #expect(p.classTitle(local, in: p.diagrams[0], grouped: false) == "app.core::Child::Local")
  let inline = try p.withNesting(.inline, in: nil).laidOut(nil, mode: .automatic)
  let d = inline.diagrams[0]
  let preview = try Preview(project: inline, diagram: d)
  #expect(preview.frames[ids[2]] == nil)
  #expect(preview.handles(d.relations[1]) != nil)
  let linked = try p.withNesting(.linked, in: nil).laidOut(nil, mode: .automatic)
  #expect(try Preview(project: linked, diagram: linked.diagrams[0]).frames.count == 4)
}

@Test func orthogonalDetourAndObstacle() throws {
  let a = CGRect(x: 0, y: 0, width: 100, height: 100)
  let b = CGRect(x: 500, y: 0, width: 100, height: 100)
  let block = CGRect(x: 180, y: -80, width: 240, height: 240)
  let search = OrthogonalSearch(obstacles: [a, block, b], existing: [], labels: [])
  let path = try #require(search.path(from: a, to: b, limit: .infinity))
  for (p, q) in zip(path, path.dropFirst()) {
    #expect(p.x == q.x || p.y == q.y)
    let part = CGRect(
      x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x) + 1, height: abs(p.y - q.y) + 1)
    #expect(!part.intersects(block))
  }
}

@Test func rejectLegacyVersions() throws {
  var doc = try example().document
  for version in 1...3 {
    doc.version = version
    let bytes = try doc.encoded()
    #expect(throws: ProjectError.self) { try Project(data: bytes) }
  }
}

@Test func packageTintIsLimitedToTab() throws {
  var p = try Project.empty().addingDiagram("Demo", kind: .class)
  let d = p.diagrams[0].id
  let box = Container(id: UUID(), name: "Test", x: 0, y: 0, width: 520, height: 340)
  p = try p.framing(box, in: d).adding(
    "InnerClass", kind: "class", in: d, at: CGPoint(x: 38, y: 84))
  for palette in [Preview.Palette.editor, .dark] {
    let view = try Preview(project: p, diagram: p.diagrams[0], palette: palette)
    #expect(view.containerFrames[box.id] == box.rect)
    let svg = String(decoding: try view.render(format: "svg"), as: UTF8.self)
    #expect(svg.contains(ClassHeader.blue.tint(dark: palette == .dark)))
    #expect(!svg.contains(palette.container))
  }
}

@Test func packageDropUsesCardCenterAndFrozenFrames() throws {
  var p = try Project.empty().addingDiagram("Demo", kind: .class)
  let d = p.diagrams[0].id
  let left = Container(id: UUID(), name: "Orders", x: 0, y: 0, width: 400, height: 310)
  let right = Container(id: UUID(), name: "Billing", x: 510, y: 0, width: 400, height: 310)
  p = try p.framing(left, in: d).framing(right, in: d)
    .adding("Order", kind: "class", in: d, at: CGPoint(x: 40, y: 70))
    .adding("Invoice", kind: "class", in: d, at: CGPoint(x: 535, y: 70))
  let diagram = p.diagrams[0]
  let id = diagram.nodes[0].elementId
  let base = try Preview(project: p, diagram: diagram)
  var move = CanvasMove([id], by: CGSize(width: 400, height: 0), from: base)
  let drop = try #require(move.packageDrop(for: id, in: diagram))
  #expect(drop.frame.minX < right.x)
  #expect(drop.target?.id == right.id)
  #expect(right.rect.contains(drop.landing))
  let invoice = try #require(base.frames[diagram.nodes[1].elementId])
  #expect(!invoice.intersects(drop.landing))
  #expect(try move.preview(in: diagram, project: p).containerFrames == base.containerFrames)
  let changed = try move.apply(to: p, in: d)
  #expect(changed.classes[id]?.package == "Billing")
  #expect(try Preview(project: changed, diagram: changed.diagrams[0]).frames[id] == drop.landing)
  move.keepPackage = true
  let locked = try Project(data: move.apply(to: p, in: d).encoded())
  #expect(locked.classes[id]?.package == "Orders")
  #expect(locked.diagrams[0].nodes[0].container == left.id)
  #expect(
    try Preview(project: locked, diagram: locked.diagrams[0]).containerFrames
      == base.containerFrames)
  let exit = CanvasMove([id], by: CGSize(width: 300, height: 0), from: base)
  let outside = try exit.apply(to: p, in: d)
  #expect(outside.classes[id]?.package == nil)
  #expect(outside.diagrams[0].nodes[0].container == nil)
  let restored = try base.movingClass(id, to: right, in: diagram, project: p)
  #expect(restored.classes[id]?.package == "Billing")
}
