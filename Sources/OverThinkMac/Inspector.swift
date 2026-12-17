import OverThinkCore
import SwiftUI

struct Inspector: View {
  let editor: Editor
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if let project = editor.project, let diagram = editor.diagram,
          let index = project.diagrams.firstIndex(where: { $0.id == diagram.id })
        {
          if let target = target {
            Button {
              editor.selection = nil
              editor.connectionTool = nil
            } label: {
              Label(localized("Elements"), systemImage: "chevron.left")
            }.buttonStyle(.plain)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
              if let id = editor.selection,
                let item = project.document.model.classes.first(where: { $0.id == id })
              {
                Text(item.name).font(.title3.bold())
                Button(localized("Rename…")) {
                  editor.inlineName = item.name
                  editor.renaming = id
                }
                MemberEditor(editor: editor, project: project, item: item, operations: false)
                MemberEditor(editor: editor, project: project, item: item, operations: true)
                DisclosureGroup(localized("Properties…")) {
                  Properties(
                    editor: editor, project: project, index: index, target: target, embedded: true
                  ).id(editor.revision)
                }
                DisclosureGroup(localized("More")) {
                  SelectionMenu(editor: editor, project: project, diagram: diagram, element: id)
                  Button(localized("Toggle Attributes")) { toggle(false) }
                  Button(localized("Toggle Operations")) { toggle(true) }
                }
              } else {
                Properties(
                  editor: editor, project: project, index: index, target: target, embedded: true
                ).id(editor.revision)
              }
              if let id = editor.selection {
                if let item = project.subjects[id], !item.actor {
                  ForEach(
                    project.diagrams.filter { item.sequences?.contains($0.id) == true }, id: \.id
                  ) { view in
                    Button("↗ " + view.name) { editor.current = view.id }
                  }
                  Button(localized("Create sequence")) {
                    editor.attempt {
                      guard let active = editor.project, let subject = active.subjects[id] else {
                        return
                      }
                      let value = try active.addingSequence(for: subject)
                      try editor.apply(value)
                      editor.current = value.diagrams.last?.id
                    }
                  }
                }
                if diagram.containers?.contains(where: { $0.id == id }) != true {
                  Button(localized("Duplicate")) { editor.duplicate() }.keyboardShortcut("d")
                  Button(localized("Connect…")) { editor.action = "Connect" }
                }
                Button(localized("Remove from Diagram"), role: .destructive) {
                  editor.removeFromDiagram(id)
                }
              } else if let id = editor.selectedConnection {
                Button(localized("Remove from Diagram"), role: .destructive) {
                  editor.removeConnection(id)
                }
              }
            }.id(target.id).disabled(editor.readOnly)
          } else {
            ToolGrid(editor: editor).disabled(editor.readOnly)
            if diagram.type == .useCase {
              let remaining = (project.document.model.subjects ?? []).filter { item in
                !diagram.nodes.contains { $0.elementId == item.id }
              }
              if !remaining.isEmpty {
                DisclosureGroup(localized("Model elements")) {
                  ForEach(remaining, id: \.id) { item in
                    Button(item.name) {
                      editor.edit {
                        try $0.adding(
                          item.name, kind: item.actor ? "actor" : "useCase", in: diagram.id)
                      }
                      editor.fit()
                    }
                  }
                }.disabled(editor.readOnly)
              }
            }
            Divider()
            DisclosureGroup(localized("Diagram")) { diagramControls }
          }
        }
      }.padding(14).controlSize(.small)
    }.inspectorColumnWidth(min: 240, ideal: 284, max: 440)
  }
  var target: PropertyTarget? {
    if editor.connectionTool != nil { return nil }
    if let id = editor.selection { return .element(id) }
    if let id = editor.selectedNote, editor.diagram?.notes?.contains(where: { $0.id == id }) == true
    {
      return .note(id)
    }
    if let id = editor.selectedConnection {
      return editor.diagram?.type == .sequence ? .event(id) : .relation(id)
    }
    return nil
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
