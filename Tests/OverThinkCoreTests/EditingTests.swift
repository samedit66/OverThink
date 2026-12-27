import Foundation
import Testing

@testable import OverThinkCore

@Test func editSharedClassAndDuplicate() throws {
  var project = try Project.empty().addingDiagram("One", kind: .class).addingDiagram(
    "Two", kind: .class)
  let a = project.diagrams[0].id
  let b = project.diagrams[1].id
  project = try project.adding("Store<T>", kind: "class", in: a, at: CGPoint(x: 18, y: 36))
  project = try project.adding("Store<T>", kind: "class", in: b)
  let id = try #require(project.elements(in: project.diagrams[0]).first?.id)
  project = try project.addingMembers(
    "- enabled: Bool = true\n+ find(id: UUID, opts: Map<Key, Value>): T", to: id)
  project = try project.duplicated(id, in: a).renamed(id, to: "Store<T & U>")
  #expect(project.classes.count == 2)
  #expect(project.elements(in: project.diagrams[1]).first?.name == "Store<T & U>")
  let svg = try Preview(project: project, diagram: project.diagrams[0]).render(format: "svg")
  let text = String(decoding: svg, as: UTF8.self)
  #expect(text.contains("Store&lt;T &amp; U&gt;"))
  #expect(text.contains("opts: Map&lt;Key, Value&gt;"))
  #expect(!text.contains("#(bounds"))
  project = try project.removingView(id, in: b)
  #expect(project.classes[id]?.members?.last?.parameters?.count == 2)
  #expect(project.diagrams[1].nodeCount == 0)
  #expect(try Project(data: project.encoded()).diagrams[0].nodes.first?.x == 18)
}

@Test func nestedEditingReflowsAndExports() throws {
  var project = try Project.empty().addingDiagram("Flow", kind: .sequence)
  let d = project.diagrams[0].id
  project = try project.adding("Client", kind: "actor", in: d).adding(
    "API", kind: "participant", in: d)
  let participants = project.elements(in: project.diagrams[0])
  for name in ["login", "read", "write"] {
    project = try project.connecting(
      participants[0].id, participants[1].id, kind: "synchronous", label: name, in: d)
  }
  let original = project.timeline(in: project.diagrams[0])
  project = try project.changingEvent(original[1].id, in: d, .wrap("par", "concurrent"))
  project = try project.changingEvent(original[0].id, in: d, .wrap("alt", "found"))
  project = try project.changingEvent(original[2].id, in: d, .gap(32))
  let diagram = project.diagrams[0]
  #expect(diagram.relationCount == 3)
  #expect(project.timeline(in: diagram).last?.depth == 2)
  let full = try Preview(project: project, diagram: diagram)
  let fragment = try #require(project.timeline(in: diagram).first)
  let row = try #require(full.messageFrames[original[0].id])
  #expect(full.messageDestination(at: row.minY) == .before(original[0].id))
  #expect(full.messageDestination(at: row.maxY) == .branch(fragment.id, 0))
  #expect(full.messageDestination(at: full.bounds.maxY) == .end)
  let collapsed = try project.changingEvent(fragment.id, in: d, .toggle)
  let short = try Preview(project: collapsed, diagram: collapsed.diagrams[0])
  #expect(short.bounds.height < full.bounds.height)
  for format in ["puml", "mermaid"] {
    let output = String(
      decoding: try project.textExport(diagram, format: format).data, as: UTF8.self)
    #expect(output.contains("alt found"))
    #expect(output.contains("par concurrent"))
    #expect(output.contains("write"))
  }
  #expect(try project.laidOut("Flow").diagrams[0].sequence?.participants.last?.x != nil)
}

@Test func renderCanonicalExamples() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let project = try ProjectFile(root.appending(path: "Tests/Fixtures/Login.ot")).project
  for diagram in project.diagrams {
    let preview = try Preview(project: project, diagram: diagram)
    let fresh = try Project(data: project.encoded())
    let baseline = diagram.type == .class ? "Auth.svg" : "SignIn.svg"
    let expected = try Data(contentsOf: root.appending(path: "Tests/Fixtures/" + baseline))
    #expect(try preview.render(format: "svg") == expected)
    let second = try Preview(project: fresh, diagram: fresh.select(diagram.name))
    #expect(try preview.render(format: "svg") == second.render(format: "svg"))
    #expect(try preview.render(format: "png").count > 500)
    #expect(try preview.render(format: "pdf").count > 500)
    #expect(preview.warnings.isEmpty)
  }
}

@Test func batchExportNeverOverwrites() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let project = try ProjectFile(root.appending(path: "Tests/Fixtures/Login.ot")).project
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  #expect(try project.exportAll(to: dir, format: "svg").isEmpty)
  #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 2)
  #expect(throws: (any Error).self) { try project.exportAll(to: dir, format: "png") }
  let view = project.diagrams[0]
  let single = try project.export(view, format: "svg", selection: view.nodes[1].elementId)
  #expect(!String(decoding: single.data, as: UTF8.self).contains("LoginService"))
}

@Test func partialLayoutKeepsPinnedNodes() throws {
  var p = try Project.empty().addingDiagram("Demo", kind: .class)
  let d = p.diagrams[0].id
  for name in ["A", "B", "C"] {
    p = try p.adding(name, kind: "class", in: d, at: CGPoint(x: 100, y: 100))
  }
  let nodes = p.diagrams[0].nodes
  p = try p.positioned(nodes[0].elementId, in: d, at: CGPoint(x: 100, y: 100))
  p = try p.laidOut(nil, mode: .automatic, selection: [nodes[0].elementId, nodes[1].elementId])
  #expect(p.diagrams[0].nodes[0].x == 100)
  #expect(p.diagrams[0].nodes[1].x != 100)
  #expect(p.diagrams[0].nodes[2].x == 100)
}

@Test func emptyCanvas() throws {
  let project = try Project.empty().addingDiagram("Draft", kind: .class)
  let preview = try Preview(project: project, diagram: project.diagrams[0])
  #expect(preview.bounds.isNull)
  #expect(throws: ProjectError.self) { try preview.render(format: "png") }
}

@Test func editorPalettePreservesStylesAndGeometry() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let project = try ProjectFile(root.appending(path: "Tests/Fixtures/Login.ot")).project
  for diagram in project.diagrams {
    let normal = try Preview(project: project, diagram: diagram)
    let editor = try Preview(project: project, diagram: diagram, palette: .editor)
    let dark = try Preview(project: project, diagram: diagram, palette: .dark)
    let original = try project.export(diagram, format: "svg").data
    for theme in [Preview.Palette.icedOut, .starStruck, .blood] {
      let themed = try Preview(project: project, diagram: diagram, palette: theme)
      #expect(normal.frames == themed.frames)
      #expect(normal.bounds == themed.bounds)
      #expect(normal.connectionPaths == themed.connectionPaths)
      let svg = String(decoding: try themed.render(format: "svg"), as: UTF8.self)
      #expect(svg.contains(theme.foreground))
      #expect(svg.contains("#49217E"))
      #expect(try project.export(diagram, format: "svg").data == original)
    }
    #expect(normal.frames == dark.frames)
    #expect(normal.bounds == dark.bounds)
    let darkSVG = String(decoding: try dark.render(format: "svg"), as: UTF8.self)
    #expect(darkSVG.contains("#BF8CFF"))
    #expect(darkSVG.contains("#49217E"))
    if diagram.type == .class {
      #expect(darkSVG.contains("#403554"))
      #expect(darkSVG.contains("#2C2C2E"))
    }
    #expect(normal.frames == editor.frames)
    #expect(normal.bounds == editor.bounds)
    let svg = String(decoding: try editor.render(format: "svg"), as: UTF8.self)
    #expect(svg.contains("#19171E"))
    #expect(svg.contains("#6E24CC"))
    #expect(svg.contains("#F1EAFE"))
    #expect(svg.contains("#49217E"))
    #expect(try normal.render(format: "svg") == editor.render(format: "svg"))
    #expect(!svg.contains("#192942"))
  }
}

@Test func editingSectionExpandsOnlyItsClass() throws {
  var project = try Project.empty().addingDiagram("Demo", kind: .class)
  let id = project.diagrams[0].id
  project = try project.adding("User", kind: "class", in: id, at: .zero)
    .adding("Target", kind: "class", in: id, at: CGPoint(x: 0, y: 340))
    .adding("Other", kind: "class", in: id)
  let nodes = project.diagrams[0].nodes.map(\.elementId)
  let owner = nodes[0]
  project = try project.connecting(owner, nodes[1], kind: "association", label: "", in: id)
  let diagram = project.diagrams[0]
  let base = try Preview(project: project, diagram: diagram)
  let sections = try #require(base.compartments[owner])
  let start = try #require(base.connectionPoints(diagram.relations[0])?.first)
  for operations in [false, true] {
    let expanded = try base.expandingSection(
      of: owner, operations: operations, by: 44, project: project, diagram: diagram)
    let parts = try #require(expanded.compartments[owner])
    #expect(parts[0].frame.height == sections[0].frame.height + (operations ? 0 : 44))
    #expect(parts[1].frame.minY == sections[1].frame.minY + (operations ? 0 : 44))
    #expect(parts[1].frame.maxY == sections[1].frame.maxY + 44)
    #expect(expanded.frames[owner]?.width == base.frames[owner]?.width)
    for node in nodes.dropFirst() { #expect(expanded.frames[node] == base.frames[node]) }
    #expect(expanded.connectionPoints(diagram.relations[0])?.first?.y == start.y + 44)
  }
  do {
    _ = try project.replacingMembers("+id: UUID\n\n+save(): Bool", of: owner, operations: false)
    Issue.record("Accepted a method in the attributes section")
  } catch let error as ProjectError {
    #expect(error.signatureLine == 3)
  }
}

@Test func headerPresetsKeepGeometryAndLocalScope() throws {
  var project = try Project.empty().addingDiagram("One", kind: .class).addingDiagram(
    "Two", kind: .class)
  let a = project.diagrams[0].id
  let b = project.diagrams[1].id
  project = try project.adding("Product", kind: "class", in: a).adding(
    "Product", kind: "class", in: b)
  let id = try #require(project.diagrams[0].nodes.first?.elementId)
  let initial = try Preview(project: project, diagram: project.diagrams[0])
  for color in ClassHeader.allCases {
    let next = try project.applying(color.appearance, to: id, in: a)
    let preview = try Preview(project: next, diagram: next.diagrams[0])
    #expect(initial.frames == preview.frames)
    #expect(next.diagrams[1].appearance(id) == Appearance())
    let svg = String(decoding: try preview.render(format: "svg"), as: UTF8.self)
    #expect(svg.contains(color.rawValue))
    #expect(svg.contains(color.tint(dark: false)))
    #expect(ClassHeader.preset(Appearance(name: "Custom", local: color.appearance.local)) == nil)
  }
}

@Test func classifierBadgeSharesTitleRowBelowStereotype() throws {
  for (kind, letter) in [
    ("class", "C"), ("abstract", "A"), ("enumeration", "E"), ("interface", "I"),
  ] {
    let base = try Project.empty().addingDiagram("Demo", kind: .class)
    let project = try base.adding(
      "CardinalDirection", kind: kind, in: base.diagrams[0].id, at: .zero)
    var scene = Scene()
    _ = try scene.classes(project.diagrams[0], project)
    func textFrame(_ value: String) -> CGRect? {
      scene.shapes.first {
        if case .text(let string, _, _, _, _, _, _) = $0 { return string == value }
        return false
      }?.frame
    }
    let title = try #require(textFrame("CardinalDirection"))
    let badge = try #require(textFrame(letter))
    let frame = try #require(scene.frames.values.first)
    #expect(abs(badge.midY - title.midY) < 1)
    #expect(badge.maxX < title.minX)
    let icon = try #require(
      scene.shapes.compactMap { shape -> CGRect? in
        guard case .box(let rect, _, _, _, _) = shape, rect.contains(badge), rect.maxX < title.minX
        else { return nil }
        return rect
      }.first)
    #expect(icon.size == CGSize(width: 22, height: 22))
    #expect(icon.minX - frame.minX == 14)
    #expect(title.minX - icon.maxX == 11)
    #expect(
      scene.shapes.contains {
        if case .text("CardinalDirection", _, 18, true, _, _, _) = $0 { return true }
        return false
      })
    #expect(frame.maxX - title.maxX >= 14)
    if kind == "interface" || kind == "enumeration" {
      let caption = try #require(textFrame("«\(kind)»"))
      #expect(caption.maxY < title.minY)
      #expect(abs(caption.midX - frame.midX) < 1)
    }
  }
}

@Test func sequenceCardsFitAllParticipantKinds() throws {
  var project = try Project.empty().addingDiagram("Flow", kind: .sequence)
  let id = project.diagrams[0].id
  for kind in SequenceDiagram.Participant.Kind.allCases {
    project = try project.adding("LongServiceName_" + kind.rawValue, kind: kind.rawValue, in: id)
  }
  let sequence = try #require(project.diagrams[0].sequence)
  var scene = Scene()
  scene.sequence(sequence, project)
  #expect(scene.warnings.isEmpty)
  for participant in sequence.participants {
    let frame = try #require(scene.frames[participant.id])
    let label = project.lifelineLabel(participant)
    let letter = String(participant.kind.rawValue.prefix(1)).uppercased()
    let texts = scene.shapes.compactMap { shape -> String? in
      guard case .text(let value, _, _, _, _, _, _) = shape, frame.contains(shape.frame)
      else { return nil }
      return value
    }
    #expect(texts.contains(label))
    #expect(texts.contains(letter))
    #expect(texts.contains("«\(participant.kind.rawValue)»") == (participant.kind != .participant))
    #expect(frame.width >= measure(label, 18, true) + 61)
  }
}

@Test func classArrowTypeIsChosenAfterCreation() throws {
  var project = try Project.empty().addingDiagram("One", kind: .class).addingDiagram(
    "Two", kind: .class)
  let a = project.diagrams[0].id
  let b = project.diagrams[1].id
  for sheet in [a, b] {
    project = try project.adding("Customer", kind: "class", in: sheet)
      .adding("Order", kind: "class", in: sheet)
  }
  let nodes = project.diagrams[0].nodes
  for sheet in [a, b, b] {
    project = try project.addingClassArrow(
      from: nodes[0].elementId, to: nodes[1].elementId, in: sheet)
  }
  #expect(Set(project.diagrams.flatMap(\.relations)).count == 3)
  let id = try #require(project.diagrams[1].relations.last)
  project = try project.changingRoute(id, in: b) {
    $0.source = Anchor(.right)
    $0.target = Anchor(.left)
    $0.routing = .straight
  }.captioning(id, in: b, title: "orders")
  for kind in Relation.Kind.allCases {
    project = try project.changingClassArrow(id, in: b) {
      $0.kind = kind
      $0.fromEnd = .empty()
      $0.fromEnd?.role = "owner"
      $0.setMultiplicity("1", source: true)
      $0.setMultiplicity("0..*", source: false)
    }
    #expect(project.relations[id]?.kind == kind)
    #expect(
      project.document.model.relations.dropLast().allSatisfy { $0.kind == .directedAssociation })
  }
  project = try project.reconnecting(
    id, in: b, from: nodes[1].elementId, to: nodes[0].elementId, reverse: true)
  #expect(project.relations[id]?.fromEnd?.multiplicity == "0..*")
  #expect(project.relations[id]?.toEnd?.role == "owner")
  #expect(project.diagrams[1].route(id).source?.side == .left)
  #expect(project.diagrams[1].route(id).label?.title == "orders")
  project = try project.changingClassArrow(id, in: b) {
    $0.setMultiplicity(nil, source: true)
    $0.setMultiplicity(nil, source: false)
  }
  #expect(project.relations[id]?.fromEnd == nil)
  #expect(project.relations[id]?.toEnd?.role == "owner")
}

@Test func useCaseMenuRejectsCyclesAndKeepsParallelArrowsIndependent() throws {
  var project = try Project.empty().addingDiagram("Shop", kind: .useCase)
  let sheet = project.diagrams[0].id
  for name in ["Order", "Pay", "Check"] {
    project = try project.adding(name, kind: "useCase", in: sheet)
  }
  let nodes = project.diagrams[0].nodes.map(\.elementId)
  let a = nodes[0]
  let b = nodes[1]
  let c = nodes[2]
  #expect(project.linkKinds(from: a, to: b) == [.include, .extend, .generalization])
  project = try project.addingUseCaseArrow(from: a, to: b, kind: .include, in: sheet)
    .addingUseCaseArrow(from: b, to: c, kind: .include, in: sheet)
  #expect(project.linkKinds(from: c, to: a) == [.extend, .generalization])
  let first = try #require(project.diagrams[0].relations.first)
  #expect(project.linkKinds(from: b, to: a, excluding: first).contains(.include))
  project = try project.addingUseCaseArrow(from: a, to: b, kind: .include, in: sheet)
  let last = try #require(project.diagrams[0].relations.last)
  var edge = try #require(project.links[last])
  edge.kind = .extend
  project = try project.updating(edge)
  #expect(project.links[first]?.kind == .include)
  #expect(project.links[last]?.kind == .extend)
}
