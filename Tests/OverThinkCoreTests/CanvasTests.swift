import Foundation
import Testing

@testable import OverThinkCore

@Test func classCompartmentsAndSignatures() throws {
  var p = try Project.empty().addingDiagram("Classes", kind: .class)
  let d = p.diagrams[0].id
  p = try p.adding("Store", kind: "class", in: d)
  let id = p.diagrams[0].nodes[0].elementId
  let empty = try Preview(project: p, diagram: p.diagrams[0])
  let sections = try #require(empty.compartments[id])
  #expect(sections.map(\.kind) == [.attribute, .operation])
  #expect(sections.allSatisfy { $0.frame.height >= 22 && $0.rows.isEmpty })
  p = try p.addingMembers("-size: Int\n+find(key: String, count: Int): Bool {static}", to: id)
  let method = try #require(p.classes[id]?.members?.last)
  let scene = try Preview(project: p, diagram: p.diagrams[0])
  let row = try #require(scene.compartments[id]?.last)
  #expect(row.member(at: CGPoint(x: row.frame.midX, y: row.frame.midY)) == method.id)
  let updated = try p.editingSignature(
    p.signature(method).replacingOccurrences(of: "key", with: "name"), of: method)
  #expect(updated.id == method.id)
  #expect(updated.parameters?.map(\.id) == method.parameters?.map(\.id))
  #expect(updated.parameters?.first?.name == "name")
  #expect(updated.isStatic == true)
  #expect(throws: ProjectError.self) { try p.editingSignature("bad(", of: method) }
}

@Test func stickyNotesFollowOnlyTheirOwner() throws {
  for kind in Diagram.Kind.allCases {
    var p = try Project.empty().addingDiagram("Test", kind: kind)
    let id = p.diagrams[0].id
    p = try p.adding(
      "A", kind: kind == .class ? "class" : kind == .activity ? "action" : "actor", in: id,
      at: .zero)
    let owner = try #require(p.elements(in: p.diagrams[0]).first?.id)
    #expect(throws: ProjectError.self) { try p.addingNote("Invalid", in: id, anchor: UUID()) }
    p = try p.addingNote("Sticky", in: id, anchor: owner)
      .addingNote("Floating", in: id, at: CGPoint(x: 0, y: 212))
    p = try Project(data: p.encoded())
    #expect(p.unknownField == nil)
    let notes = try #require(p.diagrams[0].notes)
    let sticky = notes[0].id
    let floating = notes[1].id
    p = try p.positioned(sticky, in: id, at: CGPoint(x: 250, y: 12))
    p = try p.positioned(owner, in: id, at: CGPoint(x: 70, y: 50))
    let preview = try Preview(project: p, diagram: p.diagrams[0])
    let point = CGPoint(x: 320, y: kind == .sequence ? 12 : 62)
    #expect(preview.noteFrames[sticky]?.origin == point)
    #expect(preview.noteFrames[floating]?.origin == CGPoint(x: 0, y: 212))
    #expect(String(decoding: try preview.render(format: "svg"), as: UTF8.self).contains("#FFF2B0"))
    if kind == .class {
      let deleted = try p.removingClass(owner)
      #expect(deleted.diagrams[0].notes?.first?.anchorId == nil)
    }
    p = try p.removingView(owner, in: id)
    #expect(p.diagrams[0].notes?.first?.anchorId == nil)
    #expect(try Preview(project: p, diagram: p.diagrams[0]).noteFrames[sticky]?.origin == point)
  }
}

@Test func operationAndCaptionFollowReceiver() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  var project = try ProjectFile(root.appending(path: "Fixtures/Login.ot")).project
  let sequence = try #require(project.diagrams[1].sequence)
  let op = try #require(sequence.events.first?.operationId)
  let from = sequence.participants[0].id
  let to = sequence.participants[1].id
  project = try project.connecting(
    from, to, kind: "asynchronous", label: "retry", in: project.diagrams[1].id, operation: op)
  let event = try #require(project.diagrams[1].sequence?.events.last)
  #expect(project.message(event) == "login() · retry")
  let before = try Preview(project: project, diagram: project.diagrams[1])
  let moved = try project.positioned(to, in: project.diagrams[1].id, at: CGPoint(x: 600, y: 0))
  let after = try Preview(project: moved, diagram: moved.diagrams[1])
  #expect(before.messageFrames[event.id]?.maxX != after.messageFrames[event.id]?.maxX)
  #expect(after.messageFrames[event.id]?.maxX == after.frames[to]?.midX)
}

@Test func automaticNoteClearsRelationAndKeepsPositionWhenDetached() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  let project = try ProjectFile(root.appending(path: "Fixtures/Login.ot")).project
  let d = project.diagrams[0]
  let owner = d.nodes[0].elementId
  let result = try project.addingNote("Review", in: d.id, anchor: owner)
  let note = try #require(result.diagrams[0].notes?.first)
  let preview = try Preview(project: result, diagram: result.diagrams[0])
  let frame = try #require(preview.noteFrames[note.id])
  let service = try #require(preview.frames[owner])
  #expect(frame.minY > service.midY)
  let free = preview.reanchoring(note, to: nil)
  #expect(free.anchorId == nil)
  #expect(free.x == Double(frame.minX))
  #expect(free.y == Double(frame.minY))
  let attached = preview.reanchoring(free, to: owner)
  #expect(attached.x == note.x && attached.y == note.y)
}

@Test func relationHitTestingUsesRenderedGeometry() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  let project = try ProjectFile(root.appending(path: "Fixtures/Login.ot")).project
  let diagram = project.diagrams[0]
  let id = try #require(diagram.relations.first)
  let preview = try Preview(project: project, diagram: diagram)
  // Orthogonal path and end label from Auth.svg.
  #expect(preview.relations(at: CGPoint(x: 269, y: 81), tolerance: 2) == [id])
  #expect(preview.relations(at: CGPoint(x: 290, y: 35), tolerance: 2) == [id])
  #expect(preview.relations(at: CGPoint(x: 273, y: 81), tolerance: 5) == [id])
  #expect(preview.relations(at: CGPoint(x: 273, y: 81), tolerance: 1).isEmpty)
  #expect(preview.relations(at: CGPoint(x: 245, y: 77), tolerance: 5).isEmpty)

  var copy = project.document
  copy.model.relations[0].kind = .generalization
  copy.diagrams[0].routes = [Route(relationId: id, points: [.init(x: 240, y: 71)])]
  let manual = try Project(document: copy)
  let routed = try Preview(project: manual, diagram: manual.diagrams[0])
  #expect(routed.relations(at: CGPoint(x: 240, y: 81), tolerance: 1) == [id])
  #expect(routed.relations(at: CGPoint(x: 315, y: 54), tolerance: 1) == [id])
  #expect(routed.relations(at: CGPoint(x: 269, y: 81), tolerance: 1).isEmpty)
  let removed = try manual.removingRelation(id, in: diagram.id, everywhere: false)
  #expect(removed.diagrams[0].routes?.isEmpty == true)
  #expect(removed.relations[id] != nil)
  #expect(try manual.removingRelation(id, in: diagram.id, everywhere: true).relations[id] == nil)
}

@Test func sequenceParticipantsCanBeIndependent() throws {
  var p = try Project.empty().addingDiagram("Types", kind: .class).addingDiagram(
    "Flow", kind: .sequence)
  let flow = p.diagrams[1].id
  p = try p.adding("Service", kind: "class", in: p.diagrams[0].id)
    .adding("Client", kind: "participant", in: flow)
    .adding("Service", kind: "participant", in: flow)
    .adding("Service", kind: "actor", in: flow)
  let items = try #require(p.diagrams[1].sequence?.participants)
  #expect(items[0].name == "Client" && items[0].classId == nil)
  #expect(items[1].classId == p.diagrams[0].nodes[0].elementId)
  #expect(items[2].classId == nil)
  #expect(p.classes.count == 1)
}

@Test func parallelRelationsHaveSeparateHitTargets() throws {
  for horizontal in [true, false] {
    var p = try Project.empty().addingDiagram("Objects", kind: .class)
    let id = p.diagrams[0].id
    let origin = horizontal ? CGPoint(x: 340, y: 0) : CGPoint(x: 0, y: 260)
    p = try p.adding("Group", kind: "class", in: id, at: .zero)
      .adding("GrafObject", kind: "class", in: id, at: origin)
    let nodes = p.diagrams[0].nodes
    for kind in ["generalization", "aggregation"] {
      p = try p.connecting(nodes[0].elementId, nodes[1].elementId, kind: kind, label: "", in: id)
    }
    let diagram = p.diagrams[0]
    let preview = try Preview(project: p, diagram: diagram)
    let first = try #require(preview.frames[nodes[0].elementId])
    let center = CGPoint(x: first.midX + origin.x / 2, y: first.midY + origin.y / 2)
    let parallel = CGPoint(x: center.x + (horizontal ? 0 : 24), y: center.y + (horizontal ? 24 : 0))
    #expect(preview.relations(at: center, tolerance: 3) == [diagram.relations[0]])
    #expect(preview.relations(at: parallel, tolerance: 3) == [diagram.relations[1]])
  }
}

@Test func selectedMessageFollowsRenderedSelfCall() throws {
  var p = try Project.empty().addingDiagram("Flow", kind: .sequence)
  let d = p.diagrams[0].id
  p = try p.adding("Client", kind: "participant", in: d)
  let sender = try #require(p.elements(in: p.diagrams[0]).first?.id)
  p = try p.connecting(sender, sender, kind: "self", label: "retry", in: d)
  let id = try #require(p.timeline(in: p.diagrams[0]).first?.id)
  let preview = try Preview(project: p, diagram: p.diagrams[0])
  let points = try #require(preview.connectionPoints(id))
  #expect(points.count == 4)
  for point in points {
    #expect(preview.relations(at: point, tolerance: 5) == [id])
  }
  let removed = try p.changingEvent(id, in: d, .remove)
  let after = try Preview(project: removed, diagram: removed.diagrams[0])
  #expect(after.connectionPoints(id) == nil)
  #expect(after.frames[sender] == preview.frames[sender])
}

@Test func multilineNoteUsesSeparateLinesAndPreservesPosition() throws {
  let project = try Project.empty().addingDiagram("Notes", kind: .class)
  let d = project.diagrams[0].id
  let original = try project.addingNote("First", in: d, at: CGPoint(x: 12, y: 34))
  let id = try #require(original.diagrams[0].notes?.first?.id)
  let text = "Первая\r\n\nLast"
  let edit: JSONObject = ["op": "element.update", "id": id.uuidString, "name": text]
  let updated = try original.transaction([edit]).project
  #expect(updated.diagrams[0].notes?.first?.text == text)
  let preview = try Preview(project: updated, diagram: updated.diagrams[0])
  let frame = try #require(preview.noteFrames[id])
  #expect(frame.origin == CGPoint(x: 12, y: 34))
  #expect(frame.width == CGFloat(measure("Первая") + 28))
  #expect(frame.height == 76)
  let svg = String(decoding: try preview.render(format: "svg"), as: UTF8.self)
  #expect(svg.contains(">Первая</text>"))
  #expect(svg.contains(">Last</text>"))
  var invalid = edit
  invalid["fields"] = ["text": "Other"]
  #expect(throws: ProjectError.self) { try original.transaction([invalid]) }
}
