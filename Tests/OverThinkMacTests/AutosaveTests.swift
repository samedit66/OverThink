import Foundation
import OverThinkCore
import Testing

@testable import OverThinkMac

@MainActor
private func withDocument(_ test: (Editor, URL) async throws -> Void) async throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let url = directory.appending(path: "Autosave.ot")
  let base = try Project.empty(named: "Original").addingDiagram("One", kind: .class)
  try base.encoded().write(to: url)
  let editor = Editor()
  editor.reset(base, file: try ProjectFile(url))
  defer { editor.discardProject() }
  try await test(editor, url)
}

@MainActor @Test(.timeLimit(.minutes(1))) func autosaveAndRestoreAcrossUndo() async throws {
  try await withDocument { editor, url in
    let undo = UndoManager()
    editor.undoManager = undo
    undo.groupsByEvent = false
    let base = try #require(editor.project)
    undo.beginUndoGrouping()
    try editor.apply(base.renamed(base.document.id, to: "Edited"))
    undo.endUndoGrouping()
    let edited = editor.revision
    #expect(editor.dirty)
    let save = try #require(editor.pendingSave)
    await save.value
    #expect(!editor.dirty)
    #expect(editor.revision == edited)
    #expect(try ProjectFile(url).project.name == "Edited")
    undo.undo()
    #expect(editor.dirty)
    #expect(!editor.canRestoreOpeningState)
    let undoSave = try #require(editor.pendingSave)
    await undoSave.value
    #expect(try ProjectFile(url).project.name == "Original")
    undo.redo()
    editor.save()
    #expect(try ProjectFile(url).project.name == "Edited")
    undo.beginUndoGrouping()
    editor.restoreOpeningState()
    undo.endUndoGrouping()
    #expect(editor.project?.name == "Original")
    undo.undo()
    #expect(editor.project?.name == "Edited")
    #expect(!editor.dirty)
    undo.redo()
    #expect(editor.project?.name == "Original")
    #expect(editor.dirty)
  }
}

@MainActor @Test(.timeLimit(.minutes(1))) func disablingAutosaveCancelsPendingWrite() async throws {
  try await withDocument { editor, url in
    let base = try #require(editor.project)
    try editor.apply(base.renamed(base.document.id, to: "Edited"))
    let save = try #require(editor.pendingSave)
    editor.autosave = false
    #expect(save.isCancelled)
    await save.value
    #expect(editor.dirty)
    #expect(try ProjectFile(url).project.name == "Original")
    editor.restoreOpeningState()
    #expect(!editor.dirty)
    #expect(editor.file?.isLocked == false)
  }
}

@MainActor @Test(.timeLimit(.minutes(1))) func autosavePreservesExternalChanges() async throws {
  try await withDocument { editor, url in
    let base = try #require(editor.project)
    try editor.apply(base.renamed(base.document.id, to: "Local"))
    try base.renamed(base.document.id, to: "External").encoded().write(to: url)
    let save = try #require(editor.pendingSave)
    await save.value
    #expect(editor.error != nil)
    #expect(editor.dirty)
    #expect(editor.draft != nil)
    #expect(editor.project?.name == "Local")
    #expect(try ProjectFile(url).project.name == "External")
  }
}
