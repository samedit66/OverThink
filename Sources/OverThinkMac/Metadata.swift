import OverThinkCore
import SwiftUI

struct TagEditor: View {
  @Binding var tags: [String]?
  @State var entry = ""
  var body: some View {
    Text(localized("Stereotypes")).font(.caption)
    ForEach(Array((tags ?? []).enumerated()), id: \.offset) { index, tag in
      HStack {
        Text(tag)
        Button {
          tags?.remove(at: index)
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain)
      }.padding(5).background(Brand.violet.opacity(0.1), in: Capsule())
    }
    HStack {
      TextField(localized("Add tag"), text: $entry).onSubmit { insert() }.submitScope()
      Button {
        insert()
      } label: {
        Image(systemName: "plus")
      }
    }
  }
  func insert() {
    let tag = entry.trimmingCharacters(in: .whitespacesAndNewlines)
    if !tag.isEmpty, tags?.contains(tag) != true { tags = (tags ?? []) + [tag] }
    entry = ""
  }
}

struct MetadataLinks: View {
  let editor: Editor
  let project: Project
  let diagram: Diagram
  let id: UUID
  var body: some View {
    Divider()
    HStack {
      Text("UUID").font(.caption)
      Text(id.uuidString).monospaced().lineLimit(1).truncationMode(.middle).textSelection(.enabled)
      Button {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id.uuidString, forType: .string)
      } label: {
        Image(systemName: "doc.on.doc")
      }.buttonStyle(.plain)
    }
    if let box = diagram.containers?.first(where: { $0.id == id }) {
      Text(box.name).font(.headline)
      ForEach(diagram.nodes.filter { $0.container == id }, id: \.elementId) { node in
        Button(name(node.elementId)) {
          editor.selection = node.elementId
          editor.reveal(node.elementId)
        }
      }
    }
    if let edge = project.document.model.relations.first(where: { $0.id == id }) {
      endpoints(edge.from, edge.to)
    }
    if let edge = project.links[id] { endpoints(edge.from, edge.to) }
    if let event = diagram.sequence?.orderedEvents.first(where: { $0.id == id }),
      let from = event.from, let to = event.to
    {
      endpoints(from, to)
    }
    if let participant = diagram.sequence?.participants.first(where: { $0.id == id }),
      let linked = participant.classId
    {
      Text(localized("Class") + " · " + name(linked))
    }
    if let item = project.subjects[id], item.activity == nil {
      if item.actor {
        ForEach(
          (project.document.model.links ?? []).filter {
            $0.kind == .association && ($0.from == id || $0.to == id)
          }, id: \.id
        ) { link in
          Text(name(link.from == id ? link.to : link.from))
        }
      } else {
        ForEach(project.diagrams.filter { item.sequences?.contains($0.id) == true }, id: \.id) {
          view in
          Button("↗ " + view.name) { editor.current = view.id }
        }
        Button(localized("Create sequence")) {
          editor.attempt {
            guard let active = editor.project, let subject = active.subjects[id] else { return }
            let result = try active.addingSequence(for: subject)
            try editor.apply(result)
            editor.current = result.diagrams.last?.id
          }
        }.disabled(editor.readOnly)
      }
    }
    Text(localized("Used in")).font(.headline)
    ForEach(project.diagrams, id: \.id) { view in
      let participant = view.sequence?.participants.first { $0.classId == id }
      if view.appearance(id) != nil || participant != nil {
        Button("↗ " + view.name) {
          editor.current = view.id
          let target = participant?.id ?? id
          if view.relations.contains(target)
            || view.sequence?.orderedEvents.contains(where: { $0.id == target }) == true
          {
            editor.selection = nil
            editor.selectedConnection = target
          } else if view.notes?.contains(where: { $0.id == target }) == true {
            editor.selection = nil
            editor.selectedNote = target
          } else {
            editor.selection = target
          }
          editor.reveal(target)
        }.buttonStyle(.plain).foregroundStyle(Brand.violet)
      }
    }
  }
  func name(_ id: UUID) -> String {
    project.subjects[id]?.name ?? project.document.model.classes.first { $0.id == id }?.name
      ?? editor.elements.first { $0.id == id }?.name ?? id.uuidString
  }
  func endpoints(_ from: UUID, _ to: UUID) -> some View {
    VStack(alignment: .leading) {
      Text(localized("From") + " · " + name(from))
      Text(localized("To") + " · " + name(to))
    }
  }
}
