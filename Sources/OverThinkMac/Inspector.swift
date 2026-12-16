import OverThinkCore
import SwiftUI

struct Inspector: View {
  let editor: Editor
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 8) {
        selectionControls
        Divider()
        elementList
        Divider()
        diagramControls
      }.padding(12).controlSize(.small)
    }.inspectorColumnWidth(min: 190, ideal: 230, max: 340)
  }
  @ViewBuilder private var elementList: some View {
    Section(editor.diagram?.name ?? localized("Elements")) {
      ForEach(editor.elements, id: \.id) { item in
        Button(item.name) { editor.selection = item.id }.buttonStyle(.plain)
          .foregroundStyle(
            editor.selection == item.id ? Brand.violet : Color.primary)
      }
    }
  }
  @ViewBuilder private var selectionControls: some View {
    if editor.selection != nil {
      Section(editor.selectedName) {
        if let project = editor.project, let diagram = editor.diagram,
          let id = editor.selection
        {
          SelectionMenu(editor: editor, project: project, diagram: diagram, element: id)
            .id(
              id)
        }
        Button(localized("Rename…")) { editor.action = "Rename" }
        Button(localized("Duplicate")) { editor.duplicate() }.keyboardShortcut("d")
        if editor.diagram?.type == .class {
          Button(localized("Add Members…")) { editor.action = "Members" }
          Button(localized("Toggle Attributes")) { toggle(false) }
          Button(localized("Toggle Operations")) { toggle(true) }
        }
        Button(localized("Connect…")) { editor.action = "Connect" }
        Button(localized("Remove from Diagram"), role: .destructive) {
          if let id = editor.selection { editor.removeFromDiagram(id) }
        }
      }.disabled(editor.readOnly)
    }
  }
  @ViewBuilder private var diagramControls: some View {
    if let diagram = editor.diagram, let project = editor.project {
      Section(localized("Diagram")) {
        DiagramMenu(editor: editor, project: project, diagram: diagram)
        Button(localized("Add Note…")) { editor.action = "Note" }
        if diagram.type == .sequence {
          ForEach(project.timeline(in: diagram)) { row in
            Menu(localized(row.kind) + " " + row.detail) {
              Button(localized("Properties…")) { editor.properties = .event(row.id) }
              Button(localized("Move To…")) {
                editor.event = row.id
                editor.action = "Move Event"
              }
              Button(localized("Move Up")) { change(row, .move(-1)) }
              Button(localized("Move Down")) { change(row, .move(1)) }
              Button(localized("Increase Gap")) { change(row, .gap(row.gap + 12)) }
              Button(localized("Decrease Gap")) { change(row, .gap(max(0, row.gap - 12))) }
              if row.isFragment {
                Button(localized("Collapse / Expand")) { change(row, .toggle) }
                Button(localized("Unwrap")) { change(row, .unwrap) }
              }
              Menu(localized("Wrap")) {
                ForEach(["opt", "loop", "alt", "par"], id: \.self) { kind in
                  Button(
                    kind + (["alt", "par"].contains(kind) ? localized(" with next event") : "")
                  ) {
                    editor.event = row.id
                    editor.fragment = kind
                    editor.action = "Guard"
                  }
                }
              }
              if !row.isFragment {
                Button(localized("Remove"), role: .destructive) { change(row, .remove) }
              }
            }.padding(.leading, CGFloat(row.depth) * 8)
          }
        }
      }.disabled(editor.readOnly)
    }
  }
  private func change(_ row: TimelineEntry, _ edit: Project.TimelineEdit) {
    if let current = editor.current {
      editor.edit { try $0.changingEvent(row.id, in: current, edit) }
    }
  }
  private func toggle(_ operations: Bool) {
    if let current = editor.current, let selection = editor.selection {
      editor.edit { try $0.togglingSection(selection, in: current, operations: operations) }
    }
  }
}
