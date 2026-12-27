import OverThinkCore
import SwiftUI

struct Inspector: View {
  @Bindable var editor: Editor
  @Binding var expanded: Bool
  @State private var appearance = false
  @State private var detailed = false

  private var expandButton: some View {
    let title = expanded ? "Вернуть навигацию" : "Развернуть свойства"
    return Button(
      title,
      systemImage: expanded
        ? "arrow.left" : "arrow.up.left.and.arrow.down.right"
    ) {
      expanded.toggle()
    }.labelStyle(.iconOnly).buttonStyle(.plain).help(title)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let project = editor.project, let diagram = editor.diagram,
        let index = project.diagrams.firstIndex(where: { $0.id == diagram.id })
      {
        if let name = editor.editingStyle, let style = project.document.styles?[name] {
          HStack {
            expandButton
            Text(name).fontWeight(.semibold).lineLimit(1)
          }
          ScrollView {
            VStack(alignment: .leading, spacing: 12) {
              StyleDetail(editor: editor, name: name, style: style).id(name)
            }
          }
        } else if let target,
          let id = editor.selection ?? editor.selectedNote ?? editor.selectedConnection
        {
          if !detailed, let item = project.document.model.classes.first(where: { $0.id == id }),
            diagram.type == .class
          {
            HStack(spacing: 12) {
              expandButton
              Menu {
                Button("Все свойства и метаданные") { detailed = true }
                Button(localized("Copy UUID")) {
                  NSPasteboard.general.clearContents()
                  NSPasteboard.general.setString(id.uuidString, forType: .string)
                }
                Divider()
                SelectionMenu(editor: editor, project: project, diagram: diagram, element: id)
                  .disabled(editor.readOnly)
              } label: {
                Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
              }
              .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Brand.ink).help(
                "Все свойства и действия класса")
              Spacer(minLength: 0)
              Button(localized("Deselect"), systemImage: "xmark") { editor.selection = nil }
                .labelStyle(.iconOnly).buttonStyle(.plain)
            }.font(.system(size: 13)).padding(.horizontal, 7).frame(height: 30)
            ClassInspector(editor: editor, project: project, diagram: diagram, item: item).id(id)
          } else {
            if detailed {
              Button("Краткие свойства", systemImage: "chevron.left") {
                detailed = false
                editor.metadata = false
              }.buttonStyle(.plain)
            }
            HStack {
              expandButton
              Text(editor.selectedName.isEmpty ? localized("Properties") : editor.selectedName)
                .fontWeight(.semibold).lineLimit(1).help(editor.selectedName)
              Spacer(minLength: 0)
              if editor.library != nil {
                Button("Оставить комментарий", systemImage: "bubble.left") {
                  editor.openComment(id)
                }
                .buttonStyle(.plain).labelStyle(.iconOnly).help("Оставить комментарий")
              }
              Menu {
                Button(localized("Copy UUID")) {
                  NSPasteboard.general.clearContents()
                  NSPasteboard.general.setString(id.uuidString, forType: .string)
                }
                if editor.selection != nil {
                  SelectionMenu(editor: editor, project: project, diagram: diagram, element: id)
                    .disabled(editor.readOnly)
                } else if editor.selectedConnection != nil {
                  Button(localized("Remove from Diagram"), role: .destructive) {
                    editor.removeConnection(id)
                  }.disabled(editor.readOnly)
                }
              } label: {
                Image(systemName: "ellipsis")
              }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
              Button(localized("Deselect"), systemImage: "xmark") {
                editor.selection = nil
                editor.connectionTool = nil
              }.labelStyle(.iconOnly).buttonStyle(.plain).help(localized("Deselect"))
            }
            Picker("", selection: $editor.metadata) {
              Text(localized("Properties")).tag(false)
              Text(localized("Metadata")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView {
              VStack(alignment: .leading, spacing: 10) {
                if !editor.metadata || editor.selection != nil {
                  Properties(
                    editor: editor, project: project, index: index, target: target, embedded: true,
                    metadata: editor.metadata
                  )
                  .id(editor.revision).disabled(editor.readOnly)
                }
                if editor.metadata {
                  MetadataLinks(editor: editor, project: project, diagram: diagram, id: id)
                } else {
                  if let value = diagram.appearance(id) {
                    DisclosureGroup("Оформление", isExpanded: $appearance) {
                      ObjectAppearance(editor: editor, diagram: diagram, id: id, value: value)
                        .disabled(editor.readOnly)
                    }
                  }
                  if editor.selectedConnection == id {
                    ArrowPlacement(editor: editor, diagram: diagram, id: id).disabled(
                      editor.readOnly)
                  }
                  if let item = project.document.model.classes.first(where: { $0.id == id }) {
                    MemberEditor(editor: editor, project: project, item: item, operations: false)
                      .disabled(editor.readOnly)
                    MemberEditor(editor: editor, project: project, item: item, operations: true)
                      .disabled(editor.readOnly)
                  }
                }
              }.id(target.id + String(editor.metadata)).frame(
                maxWidth: .infinity, alignment: .leading)
            }
          }
        }
      }
    }.padding(.horizontal, 14).padding(.top, 10).controlSize(.small).foregroundStyle(Brand.ink)
      .onChange(of: editor.selection) { detailed = false }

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

  var hasContent: Bool {
    editor.editingStyle != nil || target != nil
  }
}

struct DiagramActions: View {
  let editor: Editor

  var body: some View {
    if let project = editor.project, let diagram = editor.diagram {
      if diagram.type == .useCase {
        let remaining = (project.document.model.subjects ?? []).filter { item in
          item.activity == nil && !diagram.nodes.contains { $0.elementId == item.id }
        }
        if !remaining.isEmpty {
          Menu(localized("Model elements")) {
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
      if diagram.type == .sequence {
        let events = project.timeline(in: diagram)
        if !events.isEmpty {
          eventControls(events)
        }
      }
    }
  }

  private func eventControls(_ events: [TimelineEntry]) -> some View {
    Menu(localized("Events")) {
      ForEach(events) { row in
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
        }
      }
    }.disabled(editor.readOnly)
  }

  private func change(_ row: TimelineEntry, _ edit: Project.TimelineEdit) {
    if let current = editor.current {
      editor.edit { try $0.changingEvent(row.id, in: current, edit) }
    }
  }
}
