import OverThinkCore
import SwiftUI

struct SelectionMenu: View {
  let editor: Editor
  let project: Project
  let diagram: Diagram
  let element: UUID
  var body: some View {
    if diagram.containers?.contains(where: { $0.id == element }) != true {
      Button(localized("Duplicate")) { editor.duplicate() }.keyboardShortcut("d")
      Button(localized("Connect…")) { editor.action = "Connect" }
      Button(localized("Attach Note…")) {
        editor.noteAnchor = element
        editor.action = "Note"
      }
    }
    if let value = diagram.appearance(element) {
      Button(localized("Save as style…")) {
        if let base = editor.project?.appearanceBase(for: element, in: diagram) {
          editor.createStyle(value.local.over(base), assign: element)
        }
      }
    }
    Divider()
    Button(localized("Remove from Diagram"), role: .destructive) {
      editor.removeFromDiagram(element)
    }
    if diagram.type == .class && diagram.nodes.contains(where: { $0.elementId == element }) {
      Button(localized("Delete Class from Model…"), role: .destructive) {
        let counts = project.deletionCounts(element)
        if confirm(
          String(
            format: localized(
              "Remove %lld diagram views and %lld relations. Keep %lld participants, linked messages and type references as text."
            ), counts.views, counts.relations, counts.participants))
        {
          editor.edit { try $0.removingClass(element) }
        }
      }
    }
  }
  private func confirm(_ detail: String) -> Bool {
    let alert = NSAlert()
    alert.messageText = localized("Delete from Model?")
    alert.informativeText = detail
    alert.addButton(withTitle: localized("Cancel"))
    alert.addButton(withTitle: localized("Delete"))
    return alert.runModal() == .alertSecondButtonReturn
  }
}

extension Editor {
  func deleteRelation(_ id: UUID, in diagram: UUID) {
    guard !readOnly, let project else { return }
    let alert = NSAlert()
    alert.messageText = localized("Delete relation from all diagrams?")
    alert.informativeText = project.diagrams.filter { $0.relations.contains(id) }.map(\.name)
      .joined(separator: ", ")
    alert.addButton(withTitle: localized("Cancel"))
    alert.addButton(withTitle: localized("Delete"))
    if alert.runModal() == .alertSecondButtonReturn {
      edit { try $0.removingRelation(id, in: diagram, everywhere: true) }
    }
  }
}
