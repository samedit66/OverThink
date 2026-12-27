import OverThinkCore
import SwiftUI

struct ClassInspector: View {
  let editor: Editor
  let project: Project
  let diagram: Diagram
  let item: Classifier
  @State private var adding: Member.Kind?

  private var divider: some View { Rectangle().fill(Brand.line).frame(height: 1) }

  var body: some View {

    SignatureField(title: "Имя класса", value: item.name) { value in
      guard let current = editor.project else { return }
      try editor.apply(current.renamed(item.id, to: value))
    }
    divider
    members(.attribute)
    members(.operation)
    divider
    if let appearance = diagram.appearance(item.id) {
      colors(appearance)
    }
  }

  @ViewBuilder private func members(_ kind: Member.Kind) -> some View {
    let rows = (item.members ?? []).filter { $0.kind == kind }
    let operations = kind == .operation
    let addTitle = operations ? "Метод" : "Атрибут"
    let title = operations ? (rows.count > 1 ? "Методы" : "Метод") : "Атрибуты"
    let add = {
      if !editor.startSection(item.id, kind: kind) { adding = kind }
    }
    HStack {
      Text(title).font(.system(size: 12, weight: .semibold))
      Spacer()
      if operations && !rows.isEmpty {
        Button("Добавить метод", systemImage: "plus", action: add).labelStyle(.iconOnly)
          .foregroundStyle(Brand.sub)
      }
    }
    ForEach(rows, id: \.id) { member in
      let sign = member.visibility?.rawValue ?? ""
      let value = String(project.signature(member).dropFirst(sign.count))
      SignatureField(title: addTitle, value: value) { next in
        guard let current = editor.project else { return }
        let lines = rows.map { row in
          if row.id != member.id { return current.signature(row) }
          return next.isEmpty || "+-#~".contains(next.prefix(1)) ? next : sign + next
        }
        _ = try editor.applyMembers(
          lines.joined(separator: "\n"), project: current, owner: item.id, operations: operations)
      }.contextMenu {
        Button(localized("Properties…")) { editor.properties = .member(member.id) }
        Button(localized("Hide / Show")) {
          editor.edit { try $0.toggleMember(member.id, of: item.id, in: diagram.id) }
        }
      }
    }
    if adding == kind {
      SignatureField(
        title: operations ? "method()" : "name: Type", value: "", adding: true,
        cancel: { adding = nil },
        submit: { line in
          guard let current = editor.project else { return }
          let lines = rows.map(current.signature) + [line]
          _ = try editor.applyMembers(
            lines.joined(separator: "\n"), project: current, owner: item.id, operations: operations)
          adding = nil
        })
    }
    if !operations || rows.isEmpty {
      Button(addTitle, systemImage: "plus", action: add).font(.system(size: 12)).foregroundStyle(
        Brand.sub
      ).padding(.leading, 8).frame(height: 28)
    }
  }

  @ViewBuilder private func colors(_ appearance: Appearance) -> some View {
    let selected =
      appearance == Appearance() ? ClassHeader.standard(item.kind) : ClassHeader.preset(appearance)
    Text("Цвет заголовка").font(.system(size: 12, weight: .semibold))
    if selected == nil {
      Button("Собственный стиль…") { editor.properties = .element(item.id) }
      ObjectAppearance(editor: editor, diagram: diagram, id: item.id, value: appearance)
    } else {
      HStack(spacing: 6) {
        ForEach(ClassHeader.allCases, id: \.self) { color in
          let rgb =
            Int(
              (editor.canvasPalette.colors?.badge(color) ?? color.rawValue).dropFirst(), radix: 16)
            ?? 0
          Button {
            if color != selected {
              editor.edit {
                try $0.applying(
                  color == ClassHeader.standard(item.kind) ? Appearance() : color.appearance,
                  to: item.id, in: diagram.id)
              }
            }
          } label: {
            Circle().fill(Brand.adaptive(rgb, rgb)).frame(width: 18, height: 18)
              .overlay {
                if color == selected {
                  Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(
                      editor.canvasPalette.colors != nil && editor.canvasPalette.isDark
                        ? Color.black : Color.white)
                }
              }
              .padding(3).overlay { Circle().strokeBorder(Brand.line) }
          }.accessibilityLabel(color.title).help(color.title)
            .accessibilityAddTraits(color == selected ? .isSelected : [])
        }
      }
    }
  }
}

extension ClassHeader {
  fileprivate var title: String {
    switch self {
    case .violet: "Фиолетовый"
    case .blue: "Синий"
    case .green: "Зелёный"
    case .orange: "Оранжевый"
    case .pink: "Розовый"
    }
  }
}

struct SignatureField: View {
  let title: String
  let value: String
  var multiline = false
  var adding = false
  var cancel: (() -> Void)? = nil
  let submit: (String) throws -> Void
  @State private var draft: String?
  @State private var failure: String?
  @FocusState private var focused: Bool

  var body: some View {
    TextField(
      title,
      text: Binding(
        get: { draft ?? value },
        set: {
          draft = $0
          failure = nil
        }), axis: multiline ? .vertical : .horizontal
    )
    .lineLimit(multiline ? 6 : 1).textFieldStyle(.plain).focused($focused)
    .padding(.horizontal, 9).padding(.vertical, 7).frame(minHeight: 36)
    .overlay {
      RoundedRectangle(cornerRadius: 7).strokeBorder(
        failure != nil ? Color.red : focused ? Brand.violet : Brand.line)
    }
    .background { if draft != nil { CommitOnOutsideClick.validating(save) } }
    .onSubmit { if save() { focused = false } }
    .task { if adding { focused = true } }
    .onExitCommand {
      reset()
      cancel?()
      focused = false
    }
    .onChange(of: focused) { if !focused && save() { cancel?() } }
    .onChange(of: value) { reset() }
    if let failure { Text(failure).foregroundStyle(.red).font(.caption) }
  }

  private func reset() {
    draft = nil
    failure = nil
  }
  private func save() -> Bool {
    guard let draft else { return true }
    let text = multiline ? draft : draft.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      if text != value { try submit(text) }
      reset()
      return true
    } catch {
      failure = errorMessage(error)
      return false
    }
  }
}
