import Foundation
import Testing

@testable import OverThinkCore

@Test func batchReferencesAndFailureIsolation() throws {
  let p = try Project.empty().addingDiagram("A", kind: .class)
  let ops: [JSONObject] = [
    ["op": "element.create", "type": "class", "name": "Server", "ref": "s"],
    [
      "op": "member.create", "owner": ["ref": "s"], "type": "operation", "name": "start",
      "ref": "m",
    ],
    ["op": "element.create", "type": "class", "name": "Client", "ref": "c"],
    ["op": "relation.create", "from": ["ref": "c"], "to": ["ref": "s"], "type": "association"],
  ]
  let result = try p.transaction(ops)
  #expect(result.refs.count == 3)
  #expect(result.project.diagrams[0].relations.count == 1)
  #expect(result.project.classes.values.flatMap { $0.members ?? [] }.first?.name == "start")
  #expect(throws: ProjectError.self) {
    try p.transaction(ops + [["op": "member.delete", "id": ["ref": "missing"]]])
  }
  #expect(p.classes.isEmpty)
  #expect(throws: ProjectError.self) { try p.transaction(ops + [ops[0]]) }
}

@Test func sequenceBatchAndDuplicate() throws {
  let p = try Project.empty().addingDiagram("Flow", kind: .sequence)
  let result = try p.transaction([
    ["op": "sequence.participant.create", "name": "User", "type": "actor", "ref": "a"],
    ["op": "sequence.participant.create", "name": "App", "type": "participant", "ref": "b"],
    [
      "op": "sequence.message.create", "from": ["ref": "a"], "to": ["ref": "b"],
      "type": "synchronous", "label": "open", "ref": "msg",
    ],
    ["op": "sequence.fragment.create", "type": "opt", "id": ["ref": "msg"], "condition": "valid"],
    ["op": "diagram.duplicate", "name": "Copy"],
  ])
  #expect(result.project.diagrams.count == 2)
  #expect(result.project.diagrams[1].sequence?.events.first?.kind == .opt)
}

@Test func selectiveRevertKeepsLaterInsertions() throws {
  let p = try Project.empty().addingDiagram("A", kind: .class)
  let d = p.diagrams[0].id
  let first = try p.adding("First", kind: "class", in: d)
  let second = try first.adding("Second", kind: "class", in: d)
  let result = try second.merging(from: first, to: p)
  #expect(result.elements(in: result.diagrams[0]).map(\.name) == ["Second"])
  #expect(throws: ProjectError.self) { try first.transaction([["op": "layout", "mod": "manual"]]) }
}

@Test func memberParametersAndDiagramLocalRoutes() throws {
  let p = try Project.empty().addingDiagram("A", kind: .class)
  let result = try p.transaction([
    ["op": "element.create", "name": "Server", "type": "class", "ref": "s"],
    ["op": "element.create", "name": "Client", "type": "class", "ref": "c"],
    [
      "op": "member.create", "owner": ["ref": "s"], "name": "start", "type": "operation",
      "fields": ["parameters": [["name": "client", "type": ["classId": ["ref": "c"]]]]],
    ],
    [
      "op": "relation.create", "from": ["ref": "s"], "to": ["ref": "c"], "type": "association",
      "ref": "r",
    ],
    [
      "op": "relation.update", "id": ["ref": "r"], "diagram": "A",
      "fields": ["routing": "orthogonal", "points": []],
    ],
  ])
  let parameter = try #require(
    result.project.document.model.classes.first?.members?.first?.parameters?.first)
  #expect(parameter.type?.classId?.uuidString == result.refs["c"])
  #expect(result.project.diagrams.first?.routes?.first?.routing == .orthogonal)
}
