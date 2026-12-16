import Foundation
import Testing

@testable import OverThinkCore

@Test func manualAndHybridPreserveExistingFrames() throws {
  var old = try Project.empty().addingDiagram("Layout", kind: .class)
  let d = old.diagrams[0].id
  for i in 0..<4 { old = try old.adding("C\(i)", kind: "class", in: d) }
  let original = try Preview(project: old, diagram: old.diagrams[0]).frames
  let click = CGPoint(x: -310, y: 137)
  let manual = try old.adding("Manual", kind: "class", in: d, at: click)
    .arrangingChanges(from: old, in: d, mode: .manual)
  let hybrid = try old.adding("Hybrid", kind: "class", in: d)
    .arrangingChanges(from: old, in: d, mode: .hybrid)
  for project in [manual, hybrid] {
    let frames = try Preview(project: project, diagram: project.diagrams[0]).frames
    for (id, frame) in original { #expect(frames[id] == frame) }
    let added = try #require(project.diagrams[0].nodes.last)
    let frame = try #require(frames[added.elementId])
    #expect(added.x != nil)
    #expect(!original.values.contains { $0.intersects(frame) })
  }
  #expect(manual.diagrams[0].nodes.last?.x == -310)
  #expect(manual.diagrams[0].nodes.last?.y == 137)
  #expect(try old.laidOut(nil, mode: .manual).encoded() == old.encoded())
}

@Test func automaticGroupsNeighborsAndClosesGaps() throws {
  var old = try Project.empty().addingDiagram("Graph", kind: .class)
  let d = old.diagrams[0].id
  for name in ["A", "B", "C"] { old = try old.adding(name, kind: "class", in: d) }
  let ids = old.diagrams[0].nodes.map(\.elementId)
  let linked = try old.connecting(ids[0], ids[2], kind: "association", label: "", in: d)
    .arrangingChanges(from: old, in: d, mode: .automatic)
  let nodes = linked.diagrams[0].nodes
  #expect(nodes.map(\.elementId) == ids)
  #expect(try #require(nodes[2].x) < #require(nodes[1].x))
  let removed = try linked.removingView(ids[0], in: d)
  let auto = try removed.arrangingChanges(from: linked, in: d, mode: .automatic)
  let hybrid = try removed.arrangingChanges(from: linked, in: d, mode: .hybrid)
  #expect(auto.diagrams[0].nodes[0].x == 0)
  #expect(hybrid.diagrams[0].nodes[0].x == nodes[1].x)
}

@Test func participantPlacementByMode() throws {
  var old = try Project.empty().addingDiagram("Sequence", kind: .sequence)
  let d = old.diagrams[0].id
  old = try old.adding("A", kind: "actor", in: d, at: CGPoint(x: 500, y: 0))
  for mode in [Project.LayoutMode.manual, .hybrid, .automatic] {
    let p = try old.adding(
      "B", kind: "participant", in: d, at: mode == .manual ? CGPoint(x: 70, y: 10) : nil
    )
    .arrangingChanges(from: old, in: d, mode: mode)
    let people = try #require(p.diagrams[0].sequence?.participants)
    #expect(people[0].x == (mode == .automatic ? 0 : 500))
    let x = try #require(people[1].x)
    #expect(mode == .manual ? x == 70 : x > (people[0].x ?? 0))
  }
}

@Test func removingParticipantChecksNestedReferences() throws {
  var p = try Project.empty().addingDiagram("Calls", kind: .sequence)
  let d = p.diagrams[0].id
  for name in ["Caller", "Receiver", "Unused"] {
    p = try p.adding(name, kind: "participant", in: d)
  }
  let ids = p.elements(in: p.diagrams[0]).map(\.id)
  p = try p.connecting(ids[0], ids[1], kind: "synchronous", label: "run", in: d)
  let message = try #require(p.timeline(in: p.diagrams[0]).first)
  p = try p.changingEvent(message.id, in: d, .wrap("opt", "ready"))
  for id in ids.prefix(2) {
    #expect(throws: ProjectError.self) { try p.removingView(id, in: d) }
  }
  for mode in [Project.LayoutMode.manual, .hybrid, .automatic] {
    let result = try p.removingView(ids[2], in: d).arrangingChanges(from: p, in: d, mode: mode)
    #expect(result.elements(in: result.diagrams[0]).map(\.id) == Array(ids.prefix(2)))
    #expect(
      result.timeline(in: result.diagrams[0]).map(\.id) == p.timeline(in: p.diagrams[0]).map(\.id))
  }
}
