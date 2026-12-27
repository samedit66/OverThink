import OverThinkCore
import SwiftUI

struct NoteEdit: Identifiable {
  let id, diagram, revision: UUID
  let original: String
}

extension Editor {
  @discardableResult func startNote(_ id: UUID) -> Bool {
    guard !readOnly, let diagram, let original = diagram.noteText(id) else { return false }
    selection = nil
    if preview?.noteFrames[id] != nil { selectedNote = id } else { selectedConnection = id }
    noteEdit = NoteEdit(id: id, diagram: diagram.id, revision: revision, original: original)
    return true
  }

  func saveNote(_ draft: NoteEdit, text: String) throws {
    guard noteEdit?.id == draft.id else { return }
    if text != draft.original {
      guard let project, revision == draft.revision, current == draft.diagram, !readOnly else {
        throw ProjectError(localized("The project changed. Copy your edits before closing."))
      }
      try apply(project.editingNote(draft.id, in: draft.diagram, text: text))
    }
    noteEdit = nil
  }
}

struct NoteOverlay: View {
  let editor: Editor
  let draft: NoteEdit
  let rect: CGRect
  @State private var text: String
  @State private var failure: String?
  @FocusState private var focused: Bool

  init(editor: Editor, draft: NoteEdit, rect: CGRect) {
    self.editor = editor
    self.draft = draft
    self.rect = rect
    _text = State(initialValue: draft.original)
  }

  var body: some View {
    let width = max(1, min(editor.viewport.width - 8, max(115, rect.width * editor.zoom)))
    let height = min(editor.viewport.height * 0.65, max(36, rect.height * editor.zoom))
    VStack(alignment: .leading, spacing: 4) {
      TextField(localized("Note"), text: $text, axis: .vertical)
        .textFieldStyle(.plain).lineLimit(1...10).focused($focused)
        .font(.system(size: min(22, max(12, 14 * editor.zoom))))
        .onChange(of: text) { failure = nil }
        .onExitCommand { editor.noteEdit = nil }
        .onSubmit { _ = save() }
      if let failure { Text(failure).foregroundStyle(.red).font(.caption) }
    }
    .padding(8).frame(width: width).frame(minHeight: height)
    .background(Brand.paper).overlay {
      Rectangle().strokeBorder(Brand.violet, lineWidth: 1.5).allowsHitTesting(false)
    }
    .background(CommitOnOutsideClick.validating(save))
    .offset(
      x: max(
        4, min(editor.viewport.width - width - 4, rect.minX * editor.zoom + editor.offset.width)),
      y: max(
        4, min(editor.viewport.height - height - 4, rect.minY * editor.zoom + editor.offset.height))
    )
    .task {
      await Task.yield()
      if !Task.isCancelled { focused = true }
    }
  }

  private func save() -> Bool {
    do {
      try editor.saveNote(draft, text: text)
      return true
    } catch {
      failure = errorMessage(error)
      focused = true
      return false
    }
  }
}
