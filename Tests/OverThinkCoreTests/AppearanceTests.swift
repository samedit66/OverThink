import Foundation
import Testing

@testable import OverThinkCore

private func styleExample() throws -> Project {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  return try Project(data: Data(contentsOf: root.appending(path: "Examples/Shop.ot")))
}

@Test func localColorsKeepSharedInheritance() throws {
  var p = try styleExample()
  let diagram = try p.select("Domain")
  let id = diagram.nodes[0].elementId
  let base = Style(fill: "#FFFFFF", stroke: "#123456", text: "#445566", lineWidth: 3)
  p = try p.savingStyle(base, named: "Shared")
    .applying(Appearance(name: "Shared", local: Style(fill: "#00AA11")), to: id, in: diagram.id)
    .styled(diagram.nodes[1].elementId, in: diagram.id, style: "Shared")
  var next = base
  next.stroke = "#FF8800"
  p = try p.savingStyle(next, named: "Renamed", replacing: "Shared")
  let view = try p.select("Domain")
  #expect(view.uses("Renamed") == 2)
  #expect(view.nodes[0].resolved(p)?.fill == "#00AA11")
  #expect(view.nodes[0].resolved(p)?.stroke == "#FF8800")
  #expect(view.nodes[1].resolved(p) == next)
  #expect(view.nodes[0].x == diagram.nodes[0].x)
  let svg = try p.export(view, format: "svg").data
  #expect(String(decoding: svg, as: UTF8.self).contains("#00AA11"))
  let saved = try p.encoded()
  p = try Project(data: saved)
  #expect(try p.encoded() == saved)
  p = try p.removingStyle("Renamed")
  let detached = try p.select("Domain")
  #expect(detached.uses("Renamed") == 0)
  #expect(try p.export(detached, format: "svg").data == svg)
  #expect(throws: ProjectError.self) {
    try p.applying(Appearance(local: Style(fill: "#FFFF")), to: id, in: view.id)
  }
  #expect(throws: ProjectError.self) {
    try p.applying(Appearance(local: Style(lineWidth: 0)), to: id, in: view.id)
  }
}

@Test func sharedStylesAcrossViewsAndEvents() throws {
  var p = try styleExample().savingStyle(Style(stroke: "#871100"), named: "Edge")
  let shop = try p.select("Shop")
  let frame = try #require(shop.containers?.first)
  p = try p.styled(frame.id, in: shop.id, style: "Edge").styled(
    shop.relations[0], in: shop.id, style: "Edge")
  let seq = try p.select("Checkout")
  let actor = try #require(seq.sequence?.participants.first?.id)
  p = try p.connecting(actor, actor, kind: "self", label: "call", in: seq.id)
  let message = try #require(p.select("Checkout").sequence?.events.first?.id)
  p = try p.changingEvent(message, in: seq.id, .wrap("opt", "yes")).styled(
    message, in: seq.id, style: "Edge")
  p = try p.savingStyle(Style(stroke: "#445588"), named: "Signal", replacing: "Edge")
  #expect(try p.select("Checkout").appearance(message)?.name == "Signal")
  #expect(try p.select("Shop").uses("Signal") == 2)
  for name in ["Shop", "Checkout"] {
    let svg = try p.export(p.select(name), format: "svg").data
    #expect(String(decoding: svg, as: UTF8.self).contains("#445588"))
  }
  p = try p.removingView(shop.nodes[0].elementId, in: shop.id)
  #expect(try p.select("Shop").routes?.isEmpty == true)
}

@Test func metadataKeepsManualGeometry() throws {
  let project = try styleExample()
  let diagram = try project.select("Domain")
  let original = diagram.nodes[0]
  var copy = project.document
  let i = try #require(copy.model.classes.firstIndex { $0.id == original.elementId })
  copy.model.classes[i].package = "Other"
  copy.model.classes[i].details = "Test"
  copy.reconcilePackage(of: original.elementId, from: project.document)
  let result = try Project(document: copy)
  let edited = try result.select("Domain").nodes[0]
  #expect(edited.x == original.x && edited.y == original.y)
  #expect(edited.elementId == original.elementId)
  #expect(edited.container == nil)
  #expect(try Project(data: result.encoded()).document.model.classes[i].details == "Test")
}
