import OverThinkCore
import SwiftUI

struct DiagramRow: View {
  let editor: Editor
  let diagram: Diagram
  @State private var name = ""

  var body: some View {
    let selected = editor.current == diagram.id
    if editor.editingDiagram == .rename(diagram.id) {
      InlineNameField(
        title: localized("Diagram"), text: $name, commit: finish,
        cancel: { editor.editingDiagram = nil }
      )
      .padding(4)
      .onDisappear {
        if editor.editingDiagram == .rename(diagram.id) { editor.editingDiagram = nil }
      }
    } else {
      Button {
        editor.current = diagram.id
      } label: {
        Label(diagram.name, systemImage: diagram.type.symbol)
          .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          .padding(8).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background(
          Brand.violet.opacity(selected ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 7)
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
        .simultaneousGesture(TapGesture(count: 2).onEnded { rename() })
        .contextMenu {
          Button(localized("Properties…")) {
            editor.current = diagram.id
            editor.properties = .diagram
          }.disabled(editor.readOnly)
          Button(localized("Rename…")) { rename() }.disabled(editor.readOnly)
          Button(localized("Delete Diagram…"), role: .destructive) { delete() }.disabled(
            editor.readOnly)
        }
    }
  }

  private func rename() {
    guard !editor.readOnly else { return }
    editor.current = diagram.id
    name = diagram.name
    editor.editingDiagram = .rename(diagram.id)
  }

  private func finish() {
    guard editor.editingDiagram == .rename(diagram.id) else { return }
    editor.editingDiagram = nil
    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value != diagram.name, !editor.readOnly else { return }
    guard !value.isEmpty else {
      editor.error = localized("Enter a diagram name.")
      return
    }
    editor.edit { try $0.renamed(diagram.id, to: value) }
  }

  private func delete() {
    guard let project = editor.project, !editor.readOnly else { return }
    editor.attempt {
      let updated = try project.removingDiagram(diagram.id)
      let alert = NSAlert()
      alert.messageText = String(format: localized("Delete diagram “%@”?"), diagram.name)
      alert.informativeText = localized(
        "The diagram and its notes will be removed. The shared model will be kept.")
      alert.addButton(withTitle: localized("Cancel"))
      alert.addButton(withTitle: localized("Delete")).hasDestructiveAction = true
      if alert.runModal() == .alertSecondButtonReturn { try editor.apply(updated) }
    }
  }
}
