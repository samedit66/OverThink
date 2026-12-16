import OverThinkCore
import SwiftUI

struct SelectionMenu: View {
  let editor: Editor
  let project: Project
  let diagram: Diagram
  let element: UUID
  @State private var member: UUID?
  @State private var name = ""
  @State private var fill = OverThinkCore.Preview.Palette.editor.fill
  @State private var editStyle = false
  var body: some View {
    Button(localized("Properties…")) { editor.properties = .element(element) }
    Menu(localized("Style")) {
      Button(localized("Default")) {
        editor.edit { try $0.styled(element, in: diagram.id, style: nil) }
      }
      ForEach(project.styleNames, id: \.self) { style in
        Button(style) { editor.edit { try $0.styled(element, in: diagram.id, style: style) } }
      }
      Button(localized("New Style…")) {
        name = ""
        editStyle = true
      }
    }.alert(localized("New Style"), isPresented: $editStyle) {
      TextField(localized("Name"), text: $name)
      TextField("#RRGGBB", text: $fill)
      Button(localized("Create")) {
        editor.edit {
          try $0.addingStyle(name, fill: fill).styled(element, in: diagram.id, style: name)
        }
      }
      Button(localized("Cancel"), role: .cancel) {}
    }
    if diagram.type == .class {
      ForEach(project.members(of: element), id: \.id) { item in
        Menu(item.signature) {
          Button(localized("Properties…")) { editor.properties = .member(item.id) }
          Button(localized("Rename…")) {
            name = item.name
            member = item.id
          }
          Button(localized("Hide / Show")) {
            editor.edit { try $0.toggleMember(item.id, of: element, in: diagram.id) }
          }
          Button(localized("Delete from Model…"), role: .destructive) {
            if confirm(
              String(
                format: localized(
                  "Delete %@ from all diagrams? Linked messages will become plain text."), item.name
              ))
            {
              editor.edit { try $0.removingMember(item.id, of: element) }
            }
          }
        }
      }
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
      .alert(
        localized("Rename Member"),
        isPresented: Binding(get: { member != nil }, set: { if !$0 { member = nil } }),
        presenting: member
      ) { id in
        TextField(localized("Name"), text: $name)
        Button(localized("Rename")) { editor.edit { try $0.renamed(id, to: name) } }
        Button(localized("Cancel"), role: .cancel) {}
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

struct DiagramMenu: View {
  let editor: Editor
  let project: Project
  let diagram: Diagram
  var body: some View {
    Button(localized("Properties…")) { editor.properties = .diagram }
    if !project.styleNames.isEmpty {
      Menu(localized("Edit Style")) {
        ForEach(project.styleNames, id: \.self) { name in
          Button(name) { editor.properties = .style(name) }
        }
      }
    }
    ForEach(diagram.notes ?? [], id: \.id) { note in
      Button(localized("Note") + " · " + note.text) { editor.properties = .note(note.id) }
    }
    let edges = project.document.model.relations.filter { diagram.relations.contains($0.id) }
    ForEach(edges, id: \.id) { edge in
      Menu(name(edge.from) + " → " + name(edge.to)) {
        Button(localized("Relation Properties…")) { editor.properties = .relation(edge.id) }
        Button(localized("Remove from Diagram")) {
          editor.edit { try $0.removingRelation(edge.id, in: diagram.id, everywhere: false) }
        }
        Button(localized("Delete from Model…"), role: .destructive) {
          editor.deleteRelation(edge.id, in: diagram.id)
        }
      }
    }
  }
  func name(_ id: UUID) -> String {
    project.document.model.classes.first { $0.id == id }?.name ?? ""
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
