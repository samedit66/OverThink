import Foundation
import Testing

@testable import OverThinkCore

@Test func nestedExecutionsAndReplies() throws {
  var p = try Project.empty().addingDiagram("Login", kind: .sequence)
  let d = p.diagrams[0].id
  for s in ["Client", "API", "DB"] { p = try p.adding(s, kind: "participant", in: d) }
  let ids = try #require(p.diagrams[0].sequence?.participants.map(\.id))
  func preview() throws -> Preview { try Preview(project: p, diagram: p.diagrams[0]) }
  let (outer, call) = try p.sequenceCall(from: ids[0], to: ids[1], in: d, at: .end)
  p = outer
  let disabled = try p.modifying(d) { view, _ in view.sequence?.autoActivate = false }
  let text = try disabled.textExport(disabled.diagrams[0], format: "mermaid")
  #expect(!String(decoding: text.data, as: UTF8.self).contains("deactivate "))
  let first = try #require(try preview().activations.first)
  let (inner, query) = try p.sequenceCall(from: ids[1], to: ids[2], in: d, at: first.insertion)
  p = inner
  let v = try preview()
  let api = v.activations[0]
  let db = v.activations[1]
  #expect(db.parent == call)
  #expect(api.frame.height > first.frame.height)
  #expect(api.frame.maxY > db.frame.maxY)
  #expect(v.connectionPoints(query)?.first?.x == api.frame.maxX)
  #expect(v.connectionPoints(query)?.last?.x == db.frame.minX)
  let (answered, reply) = try p.answering(db, in: d)
  p = answered
  let result = try preview()
  #expect(result.activations.count == 2)
  #expect(result.connectionPoints(reply)?.last?.x == api.frame.maxX)
  #expect(result.connectionPoints(reply)?.first?.x == db.frame.minX)
  #expect(try p.answering(result.activations[1], in: d).1 == reply)
  p = try p.resizing(result.activations[1], by: 38, in: d)
  #expect(try preview().activations[0].frame.height == result.activations[0].frame.height + 38)
  #expect(try preview().activations[1].reply == reply)

  p = try Project(data: p.encoded())
  let reopened = try preview()
  #expect(reopened.activations[1].parent == call)
  #expect(reopened.activations[1].reply == reply)
  for format in ["puml", "mermaid"] {
    let exported = String(
      decoding: try p.textExport(p.diagrams[0], format: format).data, as: UTF8.self
    ).split(separator: "\n")
    #expect(exported.filter { $0.hasPrefix("activate ") }.count == 2)
    #expect(exported.filter { $0.hasPrefix("deactivate ") }.count == 2)
  }
  p = try p.removingMessage(reply, in: d, activations: reopened.activations)
  #expect(try preview().activations[1].reply == nil)
  p = try p.removingCallTree(call, in: d, activations: preview().activations)
  #expect(p.diagrams[0].sequence?.events.isEmpty == true)
}

@Test func automaticReplyStaysAfterNestedCall() throws {
  var p = try Project.empty().addingDiagram("Demo", kind: .sequence)
  let d = p.diagrams[0].id
  for s in ["Client", "API", "DB"] { p = try p.adding(s, kind: "participant", in: d) }
  let ids = try #require(p.diagrams[0].sequence?.participants.map(\.id))
  p = try p.settingAutoReply(true, in: d)
  p = try p.sequenceCall(from: ids[0], to: ids[1], in: d, at: .end).0
  let preview = try Preview(project: p, diagram: p.diagrams[0])
  let parent = try #require(preview.activations.first)
  p = try p.sequenceCall(from: ids[1], to: ids[2], in: d, at: parent.insertion).0
  let events = try #require(p.diagrams[0].sequence?.events)
  #expect(events.map(\.kind) == [.synchronous, .synchronous, .reply, .reply])
  #expect(events.last?.id == parent.reply)
  #expect(events[2].to == ids[1])
}
