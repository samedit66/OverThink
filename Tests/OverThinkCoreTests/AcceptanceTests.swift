import Foundation
import Testing

@testable import OverThinkCore

private func exampleProject() throws -> Project {
  let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  return try ProjectFile(directory.appending(path: "Tests/Fixtures/Login.ot")).project
}

@Test func insertIntoNestedBranchAndMoveAcrossFragments() throws {
  var p = try exampleProject()
  let diagram = try p.select("Sign in")
  let seq = try #require(diagram.sequence)
  let a = seq.participants[0].id
  let b = seq.participants[1].id
  let alt = seq.events[1].id
  let reply = try #require(seq.events[1].branches?.first?.events.first)
  p = try p.changingEvent(reply.id, in: diagram.id, .wrap("par", "parallel"))
  let par = try #require(p.diagrams[1].sequence?.orderedEvents.first { $0.kind == .par })
  let before = try Preview(project: p, diagram: p.diagrams[1])
  p = try p.connecting(
    a, b, kind: "asynchronous", label: "nested", in: diagram.id, destination: .branch(par.id, 1))
  let added = try #require(p.diagrams[1].sequence?.orderedEvents.first { $0.text == "nested" })
  #expect(try Preview(project: p, diagram: p.diagrams[1]).bounds.height > before.bounds.height)
  #expect(throws: ProjectError.self) {
    try p.movingEvent(alt, in: diagram.id, to: .branch(par.id, 0))
  }
  p = try p.movingEvent(added.id, in: diagram.id, to: .before(reply.id))
  let restored = try Project(data: p.encoded())
  let branch = try #require(
    restored.diagrams[1].sequence?.orderedEvents.first { $0.id == par.id }?.branches?.first)
  #expect(branch.events.map(\.id) == [added.id, reply.id])
}

@Test func automaticReplyAndManualActivations() throws {
  let project = try exampleProject()
  var doc = project.document
  doc.diagrams[1].sequence?.autoReply = true
  var p = try Project(document: doc)
  let flow = p.diagrams[1]
  let participants = try #require(flow.sequence?.participants)
  let from = participants[0].id
  let to = participants[1].id
  for kind in ["activate", "synchronous", "deactivate"] {
    p = try p.connecting(from, to, kind: kind, label: "", in: flow.id)
  }
  let seq = try #require(p.diagrams[1].sequence)
  #expect(seq.events.suffix(4).map(\.kind) == [.activate, .synchronous, .reply, .deactivate])
  #expect(seq.events.dropLast().last?.to == from)
  #expect(try Preview(project: p, diagram: p.diagrams[1]).messageFrames.count == 5)
}

@Test func externalFormatsAndMemberVisibility() throws {
  let project = try exampleProject()
  let diagram = project.diagrams[0]
  let member = try #require(project.members(of: diagram.nodes[0].elementId).last)
  let update = try project.renamed(member.id, to: "authenticate")
  for format in ["puml", "mermaid", "svg"] {
    let output = try update.export(update.diagrams[1], format: format)
    #expect(String(decoding: output.data, as: UTF8.self).contains("authenticate()"))
  }
  let mmd = try project.export(diagram, format: "mermaid")
  #expect(!String(decoding: mmd.data, as: UTF8.self).contains("{\n}"))
  let viewOnly = try project.removingRelation(
    diagram.relations[0], in: diagram.id, everywhere: false)
  #expect(viewOnly.diagrams[0].relations.isEmpty && !viewOnly.relations.isEmpty)
  #expect(
    try viewOnly.removingRelation(diagram.relations[0], in: diagram.id, everywhere: true).relations
      .isEmpty)
}

@Test func staleOwnerMustMatchAndCannotBeLive() throws {
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: dir) }
  let url = dir.appending(path: "Lock.ot")
  try exampleProject().encoded().write(to: url)
  let first = try ProjectFile(url)
  let second = try ProjectFile(url)
  try first.update { $0 }
  let token = try String(contentsOf: url.appendingPathExtension("lock"), encoding: .utf8)
  #expect(second.abandonedOwner == nil)
  #expect(throws: ProjectFile.Failure.locked) {
    try second.releaseAbandonedLock(confirmedOwner: token)
  }
  first.cancel()
  let draft = try RecoveryDraft(directory: dir, project: first.project)
  try draft.checkpoint(try first.project.addingDiagram("Recovered", kind: .class))
  #expect(try RecoveryDraft.read(draft.url).diagrams.count == 3)
  try draft.discard()
  #expect(!FileManager.default.fileExists(atPath: draft.url.path))
}

@Test func diagramNamesAreEditedByID() throws {
  let project = try exampleProject()
  let id = project.diagrams[0].id
  let renamed = try project.renamed(id, to: project.diagrams[1].name)
  #expect(try renamed.select(id.uuidString).name == "Sign in")
  #expect(try renamed.renamed(id, to: "Auth").encoded() == project.encoded())
  #expect(throws: ProjectError.self) { try project.renamed(id, to: "  ") }
}

@Test func diagramDeletionChecksExternalUsesAndKeepsModel() throws {
  let project = try exampleProject()
  let auth = try project.select("Auth")
  let flow = try project.select("Sign in")
  #expect(throws: Project.DiagramInUse.self) { try project.removingDiagram(auth.id) }
  var copy = project.document
  copy.diagrams[1].sequence?.participants[1].classId = nil
  copy.diagrams[1].sequence?.participants[1].name = "Independent"
  let linkedOperation = try Project(document: copy)
  #expect(throws: Project.DiagramInUse.self) { try linkedOperation.removingDiagram(auth.id) }
  var shared = try project.addingDiagram("Other", kind: .class)
  let other = shared.diagrams[2].id
  shared = try shared.adding("LoginService", kind: "class", in: other)
  // LoginService remains on Other and uses User as an attribute type.
  #expect(throws: Project.DiagramInUse.self) { try shared.removingDiagram(auth.id) }
  shared = try shared.adding("User", kind: "class", in: other)
  #expect(try shared.removingDiagram(auth.id).diagrams.map(\.id) == [flow.id, other])
  let empty = try project.removingDiagram(flow.id).removingDiagram(auth.id)
  let reopened = try Project(data: empty.encoded())
  #expect(reopened.diagrams.isEmpty)
  #expect(reopened.classes.keys == project.classes.keys)
  #expect(reopened.relations.keys == project.relations.keys)
  #expect(throws: ProjectError.self) { try empty.removingDiagram(auth.id) }
}
