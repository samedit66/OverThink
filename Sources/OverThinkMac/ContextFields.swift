import OverThinkCore
import SwiftUI

struct SubjectFields: View {
  @Binding var item: Subject
  let diagrams: [Diagram]
  var metadata: Bool? = nil
  var body: some View {
    if metadata != true {
      TextField(localized("Name"), text: $item.name)
      if item.activity == nil {
        Toggle(localized("Abstract"), isOn: $item.abstract.fallback(false))
        if item.actor {
          Toggle(localized("Rectangle"), isOn: $item.rectangle.fallback(false))
        } else {
          TextField(
            localized("Extension points"),
            text: Binding(
              get: { item.points?.joined(separator: "\n") ?? "" },
              set: { item.points = $0.components(separatedBy: "\n") }), axis: .vertical)
        }
      }
    }
    if metadata != false {
      TextField(localized("Description"), text: $item.details.optionalText, axis: .vertical)
        .lineLimit(2...6)
      if !item.actor && item.activity == nil {
        DisclosureGroup(localized("Scenario")) {
          TextField(
            localized("Preconditions"), text: $item.preconditions.optionalText, axis: .vertical)
          TextField(localized("Main scenario"), text: $item.main.optionalText, axis: .vertical)
          TextField(
            localized("Alternatives"), text: $item.alternatives.optionalText, axis: .vertical)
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

}
struct LinkFields: View {
  @Binding var link: UseLink
  let subjects: [Subject]
  var body: some View {
    if link.kind == .controlFlow {
      TextField(localized("Condition"), text: $link.condition.optionalText)
    } else {
      Picker(localized("Type"), selection: $link.kind) {
        ForEach(UseLink.Kind.allCases.filter { $0 != .controlFlow }, id: \.self) { kind in
          Text(localized(kind.rawValue)).tag(kind)
        }
      }.onChange(of: link.kind) {
        link.point = nil
        link.condition = nil
      }
    }
    let target = subjects.first { $0.id == link.to }
    Text((subjects.first { $0.id == link.from }?.name ?? "") + " → " + (target?.name ?? ""))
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
  let projectMembers: [Member]
  let original: String
  let revision: UUID
  init(editor: Editor, project: Project, item: Classifier, operations: Bool) {
    self.editor = editor
    revision = editor.revision
    owner = item.id
    self.operations = operations
    projectMembers = (item.members ?? []).filter {
      $0.kind == (operations ? .operation : .attribute)
    }
    original = projectMembers.map(
      project.signature
    ).joined(separator: "\n")
    _text = State(initialValue: original)
  }
  var body: some View {
    HStack {
      Text(localized(operations ? "Operations" : "Attributes")).font(.headline)
      Spacer()
      if let diagram = editor.diagram,
        let node = diagram.nodes.first(where: { $0.elementId == owner })
      {
        let hidden = (operations ? node.hideOperations : node.hideAttributes) == true
        Button {
          editor.edit { try $0.togglingSection(owner, in: diagram.id, operations: operations) }
        } label: {
          Image(systemName: hidden ? "eye.slash" : "eye")
        }.buttonStyle(.plain).help(localized("Hide / Show"))
        Menu {
          ForEach(projectMembers, id: \.id) { member in
            Menu(member.name) {
              Button(localized("Properties…")) { editor.properties = .member(member.id) }
              Button(localized("Hide / Show")) {
                editor.edit { try $0.toggleMember(member.id, of: owner, in: diagram.id) }
              }
            }
          }
        } label: {
          Image(systemName: "ellipsis")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(
          projectMembers.isEmpty)
      }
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
      if try !editor.applyMembers(text, project: project, owner: owner, operations: operations) {
        text = original
      }
    } catch { failure = errorMessage(error) }
  }
}

extension Editor {
  func applyMembers(_ text: String, project: Project, owner: UUID, operations: Bool) throws -> Bool
  {
    let value = try project.replacingMembers(text, of: owner, operations: operations)
    let ids = Set(value.members(of: owner).map(\.id))
    if project.members(of: owner).contains(where: { !ids.contains($0.id) }) {
      let alert = NSAlert()
      alert.messageText = localized("Delete members and preserve messages as text?")
      alert.addButton(withTitle: localized("Cancel"))
      alert.addButton(withTitle: localized("Delete"))
      guard alert.runModal() == .alertSecondButtonReturn else {
        return false
      }
    }
    try apply(value)
    return true
  }
}
