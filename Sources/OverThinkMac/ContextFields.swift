import OverThinkCore
import SwiftUI

struct SubjectFields: View {
  @Binding var item: Subject
  let diagrams: [Diagram]
  var body: some View {
    TextField(localized("Name"), text: $item.name)
    Toggle(localized("Abstract"), isOn: $item.abstract.fallback(false))
    TextField(localized("Description"), text: $item.details.optionalText, axis: .vertical)
      .lineLimit(2...6)
    if item.actor {
      Toggle(localized("Rectangle"), isOn: $item.rectangle.fallback(false))
    } else {
      TextField(
        localized("Extension points"),
        text: Binding(
          get: { item.points?.joined(separator: "\n") ?? "" },
          set: { item.points = $0.components(separatedBy: "\n") }), axis: .vertical)
      DisclosureGroup(localized("Scenario")) {
        TextField(
          localized("Preconditions"), text: $item.preconditions.optionalText, axis: .vertical)
        TextField(localized("Main scenario"), text: $item.main.optionalText, axis: .vertical)
        TextField(localized("Alternatives"), text: $item.alternatives.optionalText, axis: .vertical)
        TextField(
          localized("Postconditions"), text: $item.postconditions.optionalText, axis: .vertical)
      }
      DisclosureGroup(localized("Linked sequences")) {
        ForEach(diagrams.filter { $0.type == .sequence }, id: \.id) { diagram in
          Toggle(
            diagram.name,
            isOn: Binding(
              get: { item.sequences?.contains(diagram.id) == true },
              set: { on in
                var ids = item.sequences ?? []
                ids.removeAll { $0 == diagram.id }
                if on { ids.append(diagram.id) }
                item.sequences = ids
              }))
        }
      }
    }
  }
}

struct LinkFields: View {
  @Binding var link: UseLink
  let subjects: [Subject]
  var body: some View {
    KindPicker(kind: $link.kind).onChange(of: link.kind) {
      link.point = nil
      link.condition = nil
    }
    let target = subjects.first { $0.id == link.to }
    Text((subjects.first { $0.id == link.from }?.name ?? "") + " → " + (target?.name ?? ""))
    Button(localized("Reverse")) {
      let from = link.from
      link.from = link.to
      link.to = from
      link.point = nil
    }
    if link.kind == .extend {
      TextField(localized("Condition"), text: $link.condition.optionalText)
      Toggle(localized("Show condition"), isOn: $link.showCondition.fallback(true))
      Picker(localized("Extension points"), selection: $link.point) {
        Text(localized("None")).tag(String?.none)
        ForEach(target?.points ?? [], id: \.self) { Text($0).tag(Optional($0)) }
      }
    }
  }
}

struct MemberEditor: View {
  let editor: Editor
  let owner: UUID
  let operations: Bool
  @State var text: String
  @State var failure: String?
  @FocusState var focused: Bool
  let original: String
  let revision: UUID
  init(editor: Editor, project: Project, item: Classifier, operations: Bool) {
    self.editor = editor
    revision = editor.revision
    owner = item.id
    self.operations = operations
    original = (item.members ?? []).filter { ($0.kind == .operation) == operations }.map(
      project.signature
    ).joined(separator: "\n")
    _text = State(initialValue: original)
  }
  var body: some View {
    HStack {
      Text(localized(operations ? "Operations" : "Attributes")).font(.headline)
      Spacer()
      if text != original { Button(localized("Apply")) { save() } }
      Button {
        editor.properties = .newMember(owner, operations ? .operation : .attribute)
      } label: {
        Image(systemName: "plus")
      }
    }
    TextEditor(text: $text).font(.body.monospaced()).frame(minHeight: 100).focused($focused)
      .overlay(
        RoundedRectangle(cornerRadius: 5).stroke(
          failure == nil ? Color.secondary.opacity(0.25) : Color.red)
      )
      .background(CommitOnOutsideClick { if focused { save() } })
      .onChange(of: focused) { if !focused { save() } }
      .onChange(of: original) {
        text = original
        failure = nil
      }
      .onChange(of: text) { failure = nil }
    if let failure { Text(failure).foregroundStyle(.red) }

  }
  func save() {
    guard editor.revision == revision, !editor.readOnly, text != original,
      let project = editor.project
    else { return }
    do {
      let value = try project.replacingMembers(text, of: owner, operations: operations)
      let ids = Set(value.members(of: owner).map(\.id))
      if project.members(of: owner).contains(where: { !ids.contains($0.id) }) {
        let alert = NSAlert()
        alert.messageText = localized("Delete members and preserve messages as text?")
        alert.addButton(withTitle: localized("Cancel"))
        alert.addButton(withTitle: localized("Delete"))
        guard alert.runModal() == .alertSecondButtonReturn else {
          text = original
          return
        }
      }
      try editor.apply(value)
    } catch { failure = errorMessage(error) }
  }
}
