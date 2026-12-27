import OverThinkCore
import SwiftUI

struct ObjectInspector: View {
  let editor: Editor
  let project: Project
  let diagram: Diagram
  let id: UUID

  private var event: SequenceDiagram.Event? {
    diagram.sequence?.orderedEvents.first { $0.id == id }
  }
  private var link: UseLink? { project.document.model.links?.first { $0.id == id } }
  private var subject: Subject? { project.document.model.subjects?.first { $0.id == id } }

  var title: String {
    if diagram.noteText(id) != nil { return localized("Note") }
    if let event { return localized(event.kind.rawValue) }
    if let link { return localized(link.kind.rawValue) }
    if let edge = project.document.model.relations.first(where: { $0.id == id }) {
      return localized(edge.kind.rawValue)
    }
    return editor.selectedName.isEmpty ? localized("Properties") : editor.selectedName
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 13) {
        Group {
          if diagram.type == .class,
            let item = project.document.model.classes.first(where: { $0.id == id })
          {
            ClassInspector(editor: editor, project: project, diagram: diagram, item: item)
          } else if let value = diagram.noteText(id) {
            heading("Текст")
            SignatureField(title: "Заметка", value: value, multiline: true) { text in
              try update { try $0.editingNote(id, in: diagram.id, text: text) }
            }
            if let note = diagram.notes?.first(where: { $0.id == id }) {
              heading("Привязка")
              Picker(
                "Привязка",
                selection: Binding(
                  get: { note.anchorId },
                  set: { anchor in
                    guard let preview = editor.preview else { return }
                    editor.edit {
                      try $0.anchoringNote(id, in: diagram.id, to: anchor, preview: preview)
                    }
                  })
              ) {
                Text(localized("Floating")).tag(UUID?.none)
                ForEach(editor.elements, id: \.id) { Text($0.name).tag(Optional($0.id)) }
              }.labelsHidden().frame(maxWidth: .infinity)
            }
            Button("Изменить на холсте", systemImage: "pencil") { editor.startNote(id) }
              .foregroundStyle(Brand.violet)
          } else if editor.selectedConnection != nil {
            connection
          } else {
            heading(localized("Name"))
            SignatureField(title: localized("Name"), value: editor.selectedName) { name in
              try update { try $0.renamed(id, to: name) }
            }
            if let subject {
              heading(localized("Description"))
              SignatureField(
                title: localized("Description"), value: subject.details ?? "", multiline: true
              ) { text in
                try update { project in
                  var item = subject
                  item.details = text.isEmpty ? nil : text
                  return try project.updating(item)
                }
              }
            }
          }
        }.disabled(editor.readOnly || editor.noteEdit != nil)
        if editor.library != nil {
          Rectangle().fill(Brand.line).frame(height: 1)
          Button {
            editor.openComment(id)
          } label: {
            Label("Комментарий", systemImage: "text.bubble").frame(maxWidth: .infinity).frame(
              height: 30
            )
            .contentShape(Rectangle()).overlay {
              RoundedRectangle(cornerRadius: 7).strokeBorder(Brand.line)
            }
          }
        }
      }.buttonStyle(.plain).font(.system(size: 13)).padding(.vertical, 1)
    }
  }

  private func heading(_ text: String) -> some View {
    Text(text).font(.system(size: 12, weight: .semibold))
  }

  private func update(_ change: (Project) throws -> Project) throws {
    guard !editor.readOnly, editor.current == diagram.id, let current = editor.project else {
      throw ProjectError(localized("Read only"))
    }
    try editor.apply(change(current))
  }

  @ViewBuilder private var connection: some View {
    if let (from, to) = project.endpoints(id, in: diagram) {
      let names = editor.elements
      if let a = names.first(where: { $0.id == from }), let b = names.first(where: { $0.id == to })
      {
        Text(a.name + " → " + b.name).foregroundStyle(Brand.sub).lineLimit(3)
      }
    }
    if var event {
      if event.branches == nil && event.operationId == nil {
        heading("Текст")
        SignatureField(title: "Текст", value: event.text ?? "", multiline: true) { text in
          event.text = text.isEmpty ? nil : text
          try update { try $0.updatingEvent(event, in: diagram.id) }
        }
      } else if let operation = event.operationId {
        heading("Метод")
        Text(
          project.document.model.classes.flatMap { $0.members ?? [] }.first { $0.id == operation }?
            .name ?? "—")
      } else {
        heading("Ветви")
        Text((event.branches ?? []).compactMap(\.condition).joined(separator: " · "))
      }
    } else {
      if var link, link.kind == .controlFlow {
        heading(localized("Condition"))
        SignatureField(title: localized("Condition"), value: link.condition ?? "") { text in
          link.condition = text.isEmpty ? nil : text
          try update { try $0.updating(link) }
        }
      }
      heading(localized("Label"))
      SignatureField(title: localized("Label"), value: diagram.route(id).label?.title ?? "") {
        text in
        try update { try $0.captioning(id, in: diagram.id, title: text) }
      }
    }
  }
}
