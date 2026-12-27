import Foundation
import OverThinkCore
import Testing

@testable import OverThinkMac

@MainActor @Test func defaultToolsAndCreation() throws {
  for (type, tool) in [
    (Diagram.Kind.class, "class"), (.useCase, "useCase"), (.sequence, "participant"),
    (.activity, "action"),
  ] {
    let editor = Editor()
    defer { editor.discardProject() }
    let project = try Project.empty().addingDiagram("Test", kind: type)
    editor.reset(project, file: nil)
    #expect(editor.defaultElement == tool)
    #expect(!editor.elementKinds.contains("abstract"))
    let point = CGPoint(x: 120, y: 80)
    editor.locked = true
    editor.begin(tool, at: point)
    #expect(editor.creation == nil)
    editor.locked = false
    editor.begin(tool, at: point)
    #expect(editor.creation?.point == point)
    #expect(!editor.dirty)
    editor.inlineName = "Demo"
    editor.finishCreation()
    #expect(editor.elements.count == 1)
    #expect(editor.dirty)
  }
}

@MainActor @Test func sectionDraftAndAtomicSave() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Domain", kind: .class)
  let base = try empty.adding("User", kind: "abstract", in: empty.diagrams[0].id)
  let owner = try #require(base.document.model.classes.first?.id)
  let text = "+id: UUID\n+name: String"
  let project = try base.replacingMembers(text, of: owner, operations: false)
    .replacingMembers("+save(): Bool", of: owner, operations: true)
  editor.reset(project, file: nil)
  let item = try #require(project.document.model.classes.first)
  let sections = try #require(editor.preview?.compartments[owner])
  let fields = try #require(sections.first { $0.kind == .attribute })
  let draft = SectionEdit(
    editor: editor, project: project, item: item, section: fields,
    point: CGPoint(x: fields.frame.midX, y: fields.frame.minY + 14))
  #expect(draft.original == text)
  #expect(draft.cursor == draft.original.endIndex)
  let originalIDs = project.members(of: owner).map(\.id)
  #expect(throws: ProjectError.self) {
    try editor.applyMembers("+invalid(): Bool", project: project, owner: owner, operations: false)
  }
  #expect(!editor.dirty)
  let saved = try editor.applyMembers(
    text + "\n+email: String", project: project, owner: owner, operations: false)
  #expect(saved)
  let updated = try #require(editor.project)
  let members = updated.members(of: owner)
  #expect(members.count == 4)
  #expect(Set(originalIDs).isSubset(of: Set(members.map(\.id))))
  #expect(updated.document.model.classes.first?.kind == .abstract)
}

@MainActor @Test func inspectorFollowsSelection() {
  let editor = Editor()
  let inspector = Inspector(editor: editor, expanded: .constant(false))
  #expect(!inspector.hasContent)
  editor.selection = UUID()
  #expect(inspector.hasContent)
  editor.connectionTool = "association"
  #expect(!inspector.hasContent)
  editor.connectionTool = nil
  editor.selection = nil
  #expect(!inspector.hasContent)
  editor.selectedConnection = UUID()
  #expect(inspector.hasContent)
  editor.selectedConnection = nil
  editor.editingStyle = "Primary"
  #expect(inspector.hasContent)
  editor.editingStyle = nil
  #expect(!inspector.hasContent)
}

@MainActor @Test func placementSamplesCoverEveryToolWithoutEditing() throws {
  for type in Diagram.Kind.allCases {
    let editor = Editor()
    let project = try Project.empty().addingDiagram("Example", kind: type)
    editor.reset(project, file: nil)
    let revision = editor.revision
    for palette in [OverThinkCore.Preview.Palette.editor, .dark] {
      editor.canvasPalette = palette
      for kind in editor.elementKinds + ["Note"]
      where ActivityKind(rawValue: kind)?.hasTitle != false {
        editor.begin(kind, at: CGPoint(x: 25, y: 30))
        let draft = try #require(editor.creation)
        let sample = try #require(draft.sample(editor), "Missing preview for \(type) \(kind)")
        #expect(sample.frame.contains(sample.titleFrame))
        #expect(sample.isParticipant == (type == .sequence && kind != "Note"))
        editor.creation = nil
        #expect(editor.revision == revision)
        #expect(editor.elements.isEmpty)
      }
    }
  }
}

@MainActor @Test func drawnPackageCapturesOnlyHighlightedClasses() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Domain", kind: .class)
  let id = empty.diagrams[0].id
  let project = try empty.adding("First", kind: "class", in: id, at: CGPoint(x: 30, y: 65))
    .adding("Second", kind: "interface", in: id, at: CGPoint(x: 250, y: 70))
    .adding("Outside", kind: "class", in: id, at: CGPoint(x: 455, y: 75))
    .adding("Existing", kind: "package", in: id, at: CGPoint(x: 0, y: 200))
    .adding("Owned", kind: "class", in: id, at: CGPoint(x: 50, y: 255))
  editor.reset(project, file: nil)
  editor.begin("package")
  #expect(editor.placement == "package")
  editor.placement = nil
  let size = CGSize(width: 480, height: 410)
  editor.begin("package", at: .zero, size: size)
  let draft = try #require(editor.creation)
  let area = try #require(draft.captureArea)
  let sample = try #require(draft.sample(editor))
  #expect(sample.frame == area)
  let preview = try #require(editor.preview)
  let diagram = project.diagrams[0]
  let captured = project.captureCandidates(in: area, diagram: diagram, preview: preview)
  #expect(captured == Set(diagram.nodes.prefix(2).map(\.elementId)))
  #expect(!editor.dirty)
  editor.inlineName = "Sales"
  editor.finishCreation()
  let updated = try #require(editor.diagram)
  let box = try #require(updated.containers?.last)
  #expect(box.rect == area)
  #expect(Set(updated.nodes.filter { $0.container == box.id }.map(\.elementId)) == captured)
  #expect(updated.nodes.last?.container == diagram.nodes.last?.container)
  #expect(editor.preview?.frames == preview.frames)
}

@MainActor @Test func arrangeDiagramIsOneShot() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Domain", kind: .class)
  let id = empty.diagrams[0].id
  let project = try empty.adding("First", kind: "class", in: id, at: CGPoint(x: 900, y: 800))
  editor.reset(project, file: nil)
  editor.layout()
  let arranged = try #require(editor.diagram?.nodes.first)
  #expect(arranged.x != 900 || arranged.y != 800)
  editor.edit { try $0.adding("Second", kind: "class", in: id, at: CGPoint(x: 700, y: 600)) }
  #expect(editor.diagram?.nodes.last?.x == 700)
  #expect(editor.diagram?.nodes.last?.y == 600)
}

@MainActor @Test func inlineDiagramCreation() throws {
  for kind in Diagram.Kind.allCases {
    let editor = Editor()
    defer { editor.discardProject() }
    editor.newProject()
    let original = editor.current
    editor.stylesTab = true
    editor.chooseDiagramKind()
    #expect(!editor.stylesTab)
    #expect(editor.editingDiagram == .choose)
    editor.editingDiagram = .create(kind)
    editor.finishDiagram(kind, name: "  ")
    #expect(editor.editingDiagram == nil)
    #expect(!editor.dirty)
    #expect(editor.current == original)

    editor.editingDiagram = .create(kind)
    editor.finishDiagram(kind, name: "  Demo  ")
    editor.finishDiagram(kind, name: "Duplicate")
    #expect(editor.project?.diagrams.count == 2)
    #expect(editor.diagram?.name == "Demo")
    #expect(editor.diagram?.type == kind)
    #expect(editor.dirty)

    editor.locked = true
    editor.chooseDiagramKind()
    #expect(editor.editingDiagram == nil)
    editor.editingDiagram = .create(kind)
    editor.finishDiagram(kind, name: "Locked")
    #expect(editor.project?.diagrams.count == 2)
  }
}

@Test func toolHintsStayInsideWorkspace() {
  let area = CGSize(width: 440, height: 360)
  let hint = CGSize(width: 210, height: 26)
  for position in ToolPosition.allCases {
    for last in [false, true] {
      let x = position.vertical ? position == .right : last
      let y = position.vertical ? last : position == .bottom
      let button = CGRect(
        x: x ? area.width - 38 : 6, y: y ? area.height - 38 : 6, width: 32, height: 32)
      let origin = position.hintOffset(for: button, hint: hint, in: area)
      let frame = CGRect(origin: origin, size: hint)
      #expect(CGRect(origin: .zero, size: area).contains(frame))
      #expect(!frame.intersects(button))
    }
  }
}

@MainActor @Test func activityToolsCreateAndConnectSymbols() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let project = try Project.empty().addingDiagram("Flow", kind: .activity)
  editor.reset(project, file: nil)
  #expect(editor.connectionKinds == ["controlFlow"])
  for (index, kind) in ["initial", "decision", "fork", "join", "merge", "final"].enumerated() {
    editor.begin(kind, at: CGPoint(x: 100, y: 80 * index))
    #expect(editor.creation == nil)
    #expect(editor.elements.count == index + 1)
  }
  let start = try #require(editor.elements.first?.id)
  let end = try #require(editor.elements.last?.id)
  #expect(!editor.accepts(end, kind: "controlFlow"))
  editor.connectionSource = start
  #expect(editor.accepts(end, kind: "controlFlow"))
  try editor.connect(
    try #require(editor.project), from: start, to: end, kind: "controlFlow",
    diagram: project.diagrams[0].id)
  #expect(editor.diagram?.relations.count == 1)
}

@MainActor @Test func classTitleAndAppendStayInsideCard() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let base = try Project.empty().addingDiagram("One", kind: .class)
  let project = try base.adding("Invoice", kind: "class", in: base.diagrams[0].id, at: .zero)
  let id = try #require(project.diagrams[0].nodes.first?.elementId)
  editor.reset(try project.addingMembers("-id: UUID\n+pay()", to: id), file: nil)
  let frame = try #require(editor.preview?.frames[id])
  for scale: CGFloat in [0.4, 0.8, 1, 2] {
    let input = CreationOverlay.classField(
      frame: frame, origin: CGPoint(x: 40, y: 20), scale: scale,
      viewport: CGSize(width: 900, height: 600),
      title: try #require(editor.preview?.classTitleFrame(id)))
    #expect(input.minX >= 40 + 40 * scale)
    #expect(input.maxX < 40 + frame.width * scale)
    #expect(abs(input.midY - (20 + 25 * scale)) <= 3 * scale)
  }
  for kind in [Member.Kind.attribute, .operation] {
    #expect(editor.startSection(id, kind: kind))
    let edit = try #require(editor.sectionEdit)
    #expect(edit.initialText == edit.original + "\n")
    #expect(edit.cursor == edit.initialText.endIndex)
    #expect(editor.properties == nil)
  }
}

@MainActor @Test func inlineNoteKeepsAnchorAndRejectsStaleDrafts() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  for type in [Diagram.Kind.class, .activity, .useCase, .sequence] {
    let base = try Project.empty().addingDiagram("Test", kind: type)
    let diagram = base.diagrams[0].id
    editor.reset(base, file: nil)
    let project = try base.adding("Owner", kind: editor.defaultElement, in: diagram)
    let owner = try #require(project.elements(in: project.diagrams[0]).first?.id)
    let value = try project.addingNote("Before", in: diagram, anchor: owner)
    editor.reset(value, file: nil)
    let note = try #require(editor.diagram?.notes?.first)
    #expect(editor.startNote(note.id))
    let draft = try #require(editor.noteEdit)
    #expect(throws: ProjectError.self) { try editor.saveNote(draft, text: " ") }
    try editor.saveNote(draft, text: "One\nTwo")
    #expect(editor.diagram?.noteText(note.id) == "One\nTwo")
    #expect(editor.diagram?.notes?.first?.anchorId == owner)
    #expect(editor.noteEdit == nil && editor.properties == nil)
    #expect(editor.startNote(note.id))
    let stale = try #require(editor.noteEdit)
    try editor.apply(value)
    #expect(throws: ProjectError.self) { try editor.saveNote(stale, text: "Lost") }
    #expect(editor.diagram?.noteText(note.id) == "Before")
  }
}

@MainActor @Test func editSequenceNoteWithoutChangingParticipants() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let base = try Project.empty().addingDiagram("Test", kind: .sequence)
  let sheet = base.diagrams[0].id
  let withOwner = try base.adding("Client", kind: "participant", in: sheet)
  let owner = try #require(withOwner.diagrams[0].sequence?.participants.first?.id)
  let project = try withOwner.connecting(owner, owner, kind: "note", label: "First", in: sheet)
  editor.reset(project, file: nil)
  let id = try #require(editor.diagram?.sequence?.orderedEvents.first?.id)
  #expect(editor.startNote(id))
  let draft = try #require(editor.noteEdit)
  try editor.saveNote(draft, text: "Second")
  #expect(editor.diagram?.noteText(id) == "Second")
  #expect(editor.diagram?.sequence?.orderedEvents.first?.to == owner)
  #expect(editor.selectedConnection == id)
}
