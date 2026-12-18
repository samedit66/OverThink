import Foundation
import OverThinkCore
import Testing

@testable import OverThinkMac

@MainActor @Test func defaultToolsAndCreation() throws {
  for (type, tool) in [
    (Diagram.Kind.class, "class"), (.useCase, "useCase"), (.sequence, "participant"),
  ] {
    let editor = Editor()
    defer { editor.discardProject() }
    let project = try Project.empty().addingDiagram("Test", kind: type)
    editor.reset(project, file: nil)
    #expect(editor.defaultElement == tool)
    #expect(!editor.elementKinds.contains("abstract"))
    let point = CGPoint(x: 120, y: 80)
    editor.viewOnly = true
    editor.begin(tool, at: point)
    #expect(editor.creation == nil)
    editor.viewOnly = false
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
    point: CGPoint(x: fields.frame.midX, y: fields.frame.maxY - 14))
  #expect(draft.original == text)
  #expect(draft.original[draft.cursor...] == "+name: String")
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
  let inspector = Inspector(editor: editor)
  #expect(!inspector.hasContent)
  editor.selection = UUID()
  #expect(inspector.hasContent)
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
