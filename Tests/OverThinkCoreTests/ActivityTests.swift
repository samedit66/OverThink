import Foundation
import Testing

@testable import OverThinkCore

@Test func activityFixtureAndTextExports() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let input = try ProjectFile(root.appending(path: "Examples/Checkout.ot")).project
  let project = try Project(data: input.encoded())
  #expect(project.unknownField == nil)
  let diagram = try project.select(nil)
  let preview = try Preview(project: project, diagram: diagram)
  let expected = try Data(contentsOf: root.appending(path: "Tests/Fixtures/Checkout.svg"))
  #expect(try preview.render(format: "svg") == expected)
  #expect(preview.warnings.isEmpty)
  let nodes = diagram.nodes.map(\.elementId)
  #expect(preview.frames[nodes[3]]?.midY == preview.frames[nodes[4]]?.midY)
  for format in ["puml", "mmd"] {
    let output = try project.textExport(diagram, format: format)
    let text = String(decoding: output.data, as: UTF8.self)
    #expect(text.contains("[approved]"))
    #expect(text.contains("Notify customer"))
    if format == "mmd" {
      #expect(text.contains("flowchart TD"))
      #expect(text.components(separatedBy: "-->").count == diagram.relations.count + 1)
    } else {
      #expect(text.contains("if (Approved?) then ([approved])"))
      #expect(text.contains("fork\n:Notify customer;\nfork again\n:Log result;\nend fork"))
    }
  }
}

@Test func activityValidationAndLayout() throws {
  var p = try Project.empty().addingDiagram("Flow", kind: .activity)
  let d = p.diagrams[0].id
  p = try p.adding("Service", kind: "swimlane", in: d, at: .zero)
    .adding("Start", kind: "initial", in: d, at: CGPoint(x: 120, y: 60))
    .adding("5 min", kind: "timeEvent", in: d, at: CGPoint(x: 80, y: 120))
    .adding("Retry", kind: "action", in: d)
    .adding("Retry", kind: "action", in: d)
    .adding("End", kind: "final", in: d)
  let ids = p.elements(in: p.diagrams[0]).map(\.id)
  #expect(Set(ids).count == 5)
  for (a, b) in [(0, 1), (1, 2), (2, 3), (3, 1), (3, 4)] {
    p = try p.connecting(ids[a], ids[b], kind: "controlFlow", label: "", in: d)
  }
  for (a, b) in [(1, 0), (4, 1), (1, 1)] {
    #expect(throws: ProjectError.self) {
      try p.connecting(ids[a], ids[b], kind: "controlFlow", label: "", in: d)
    }
  }
  #expect(throws: ProjectError.self) { try p.adding("Bad", kind: "actor", in: d) }
  #expect(throws: ProjectError.self) {
    try p.connecting(ids[2], ids[3], kind: "include", label: "", in: d)
  }
  let point = CGPoint(x: 100, y: 150)
  p = try p.positioned(ids[1], in: d, at: point).laidOut(nil, mode: .automatic)
  let diagram = p.diagrams[0]
  #expect(diagram.nodes[1].container == diagram.containers?.first?.id)
  let preview = try Preview(project: p, diagram: diagram)
  #expect(preview.frames[ids[1]]?.origin == point)
  #expect(preview.frames.count == 5)
  #expect(try preview.render(format: "pdf").count > 500)
  p = try p.addingDiagram("Cases", kind: .useCase)
  let cases = p.diagrams[1].id
  p = try p.adding("Retry", kind: "useCase", in: cases)
  #expect(p.diagrams[1].nodes.first?.elementId != ids[2])
  #expect(throws: ProjectError.self) {
    try p.modifying(cases) { view, _ in view.nodes.append(diagram.nodes[2]) }
  }
}
