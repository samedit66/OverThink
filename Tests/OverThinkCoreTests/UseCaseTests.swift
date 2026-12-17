import Foundation
import Testing

@testable import OverThinkCore

@Test func useCaseGraphAndLinkedSequence() throws {
  var p = try Project.empty().addingDiagram("Shop", kind: .useCase)
  let id = p.diagrams[0].id
  p = try p.adding("Customer", kind: "actor", in: id).adding("Order", kind: "useCase", in: id)
    .adding("Pay", kind: "useCase", in: id)
  let nodes = p.elements(in: p.diagrams[0]).map(\.id)
  p = try p.connecting(nodes[0], nodes[1], kind: "association", label: "", in: id)
    .connecting(nodes[1], nodes[2], kind: "include", label: "", in: id)
  #expect(throws: ProjectError.self) {
    try p.connecting(nodes[2], nodes[1], kind: "include", label: "", in: id)
  }
  #expect(throws: ProjectError.self) {
    try p.connecting(nodes[0], nodes[1], kind: "extend", label: "", in: id)
  }
  let item = try #require(p.subjects[nodes[1]])
  p = try p.addingSequence(for: item).laidOut("Shop", mode: .automatic)
  #expect(p.elements(in: p.diagrams[1]).first?.name == "Customer")
  #expect(p.subjects[item.id]?.sequences == [p.diagrams[1].id])
  let saved = try p.encoded()
  #expect(try Project(data: saved).encoded() == saved)
  let svg = try p.export(p.diagrams[0], format: "svg").data
  #expect(String(decoding: svg, as: UTF8.self).contains("<ellipse"))
  let text = try p.export(p.diagrams[0], format: "puml").data
  #expect(String(decoding: text, as: UTF8.self).contains("<<include>>"))
  p = try p.removingView(item.id, in: id)
  #expect(p.diagrams[0].relations.isEmpty)
  #expect(p.subjects[item.id] != nil)
}

@Test func packageMoveRenameAndDetach() throws {
  var p = try Project.empty().addingDiagram("Domain", kind: .class)
  let id = p.diagrams[0].id
  p = try p.adding("API", kind: "package", in: id, at: .zero)
    .adding("Client", kind: "class", in: id, at: CGPoint(x: 42, y: 70))
  let box = try #require(p.diagrams[0].containers?.first)
  let node = p.diagrams[0].nodes[0].elementId
  #expect(p.classes[node]?.package == "API")
  p = try p.positioned(box.id, in: id, at: CGPoint(x: 10, y: 15)).renamed(box.id, to: "HTTP")
  #expect(p.diagrams[0].nodes[0].x == 52)
  #expect(p.diagrams[0].nodes[0].y == 85)
  #expect(p.classes[node]?.package == "HTTP")
  let detached = try p.positioned(node, in: id, at: CGPoint(x: 900, y: 500))
  #expect(detached.classes[node]?.package == nil)
  p = try p.removingView(box.id, in: id)
  #expect(p.diagrams[0].nodes[0].container == nil)
  #expect(p.classes[node]?.package == "HTTP")
}

@Test func multilineRenamePreservesMessageReference() throws {
  var p = try Project.empty().addingDiagram("Domain", kind: .class)
  let d = p.diagrams[0].id
  p = try p.adding("User", kind: "class", in: d)
  let owner = p.diagrams[0].nodes[0].elementId
  p = try p.addingMembers("-id: UUID\n+login(name: String): Bool", to: owner).addingDiagram(
    "Login", kind: .sequence)
  let method = p.members(of: owner)[1].id
  let seq = p.diagrams[1].id
  p = try p.adding("A", kind: "actor", in: seq).adding("User", kind: "participant", in: seq)
  let ids = p.elements(in: p.diagrams[1]).map(\.id)
  p = try p.connecting(ids[0], ids[1], kind: "synchronous", label: "", in: seq, operation: method)
  p = try p.replacingMembers("+enter(name: String): Bool", of: owner, operations: true)
  #expect(p.members(of: owner)[1].id == method)
  #expect(p.diagrams[1].sequence?.events.first?.operationId == method)
  #expect(throws: ProjectError.self) {
    try p.replacingMembers("field", of: owner, operations: true)
  }
  p = try p.replacingMembers("", of: owner, operations: true)
  #expect(p.diagrams[1].sequence?.events.first?.operationId == nil)
  #expect(p.diagrams[1].sequence?.events.first?.text?.contains("enter") == true)
}
