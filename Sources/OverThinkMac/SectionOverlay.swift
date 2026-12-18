import OverThinkCore
import SwiftUI

struct SectionEdit: Identifiable {
  let id = UUID()
  let owner, revision: UUID
  let operations: Bool
  let frame: CGRect
  let original: String
  let cursor: String.Index

  @MainActor init(
    editor: Editor, project: Project, item: Classifier, section: Compartment, point: CGPoint
  ) {
    owner = item.id
    revision = editor.revision
    frame = section.frame
    let methods = section.kind == .operation
    operations = methods
    let members = (item.members ?? []).filter { ($0.kind == .operation) == methods }
    let lines = members.map(project.signature)
    let text = lines.joined(separator: "\n")
    original = text
    if let row = section.member(at: point), let index = members.firstIndex(where: { $0.id == row })
    {
      cursor = text.index(
        text.startIndex, offsetBy: lines.prefix(index).reduce(0) { $0 + $1.count + 1 })
    } else {
      cursor = text.endIndex
    }
  }
}

struct SectionOverlay: View {
  let editor: Editor
  let draft: SectionEdit
  @State private var text: String
  @State private var selection: TextSelection?
  @State private var failure: String?
  @FocusState private var focused: Bool

  init(editor: Editor, draft: SectionEdit) {
    self.editor = editor
    self.draft = draft
    _text = State(initialValue: draft.original)
    _selection = State(initialValue: TextSelection(insertionPoint: draft.cursor))
  }

  var body: some View {
    let area = editor.viewport
    let rect = draft.frame
    let lines = text.components(separatedBy: "\n")
    let width = min(
      max(180, area.width - 8),
      max(rect.width * editor.zoom, 240, CGFloat(lines.map(\.count).max() ?? 0) * 8 + 36))
    let height = min(max(96, area.height - 80), max(96, CGFloat(lines.count) * 19 + 64))
    VStack(alignment: .leading, spacing: 4) {
      TextEditor(text: $text, selection: $selection)
        .font(.body.monospaced()).focused($focused)
        .accessibilityLabel(localized(draft.operations ? "Operations" : "Attributes"))
        .onChange(of: text) { failure = nil }
        .onKeyPress(.return, phases: .down) { key in
          guard key.modifiers.contains(.command) else { return .ignored }
          save()
          return .handled
        }
        .onExitCommand { editor.sectionEdit = nil }
      if let failure {
        Text(failure).foregroundStyle(.red).font(.caption).lineLimit(2).help(failure)
      }
      HStack {
        Text(localized(draft.operations ? "Operations" : "Attributes")).foregroundStyle(.secondary)
        Spacer()
        Button(localized("Cancel")) { editor.sectionEdit = nil }.keyboardShortcut(.cancelAction)
        Button(localized("Apply")) { save() }.keyboardShortcut(.return, modifiers: .command)
      }.controlSize(.small)
    }
    .padding(6).frame(width: width, height: height + (failure == nil ? 0 : 32))
    .background(.background, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).stroke(failure == nil ? Brand.violet : .red))
    .background(CommitOnOutsideClick.validating(save))
    .offset(
      x: max(2, min(area.width - width - 4, rect.minX * editor.zoom + editor.offset.width)),
      y: max(2, min(area.height - height - 76, rect.minY * editor.zoom + editor.offset.height))
    )
    .task {
      await Task.yield()
      focused = true
    }
  }

  @discardableResult private func save() -> Bool {
    guard editor.sectionEdit?.id == draft.id else { return true }
    if text != draft.original {
      guard editor.revision == draft.revision, !editor.readOnly, let project = editor.project else {
        failure = localized("The project changed. Copy your edits before closing.")
        return false
      }
      do {
        guard
          try editor.applyMembers(
            text, project: project, owner: draft.owner, operations: draft.operations)
        else { return false }
      } catch {
        failure = errorMessage(error)
        return false
      }
    }
    editor.sectionEdit = nil
    return true
  }
}
