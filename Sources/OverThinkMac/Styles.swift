import OverThinkCore
import SwiftUI

private let presets: [(String, Style)] = [
  ("Primary", Style(fill: "#FFFFFF", stroke: "#6E24CC")),
  ("Purple", Style(fill: "#F1EAFE", stroke: "#6E24CC")),
  ("Blue", Style(fill: "#E5F0FF", stroke: "#3478C8")),
  ("Green", Style(fill: "#E4F6EA", stroke: "#27864B")),
  ("Orange", Style(fill: "#FFF0DC", stroke: "#C97920")),
  ("Red", Style(fill: "#FFE5E5", stroke: "#C74444")),
  ("Gray", Style(fill: "#F0F1F4", stroke: "#737780")),
]
private let linePresets: [(String, Style)] = [
  ("Primary", "#19171E"), ("dependency", "#737780"), ("Important", "#6E24CC"),
  ("Success", "#27864B"), ("Error", "#C74444"), ("Secondary", "#94A3B8"),
].map { name, color in
  var s = Style(stroke: color, lineWidth: name == "Important" ? 3 : 1.5)
  s.arrow = ArrowStyle()
  if name == "dependency" || name == "Secondary" {
    s.arrow?.free = true
    s.arrow?.pattern = .dashed
  }
  return (name, s)
}
private let standard = Style(fill: "#FFFFFF", stroke: "#6E24CC", text: "#19171E", lineWidth: 1.5)

extension Editor {
  func changeAppearance(commit: Bool, _ change: (Project) throws -> Project) {
    guard !readOnly, let project, let current else { return }
    attempt {
      let result = try change(project)
      if commit {
        try apply(result)
      } else {
        preview = try OverThinkCore.Preview(
          project: result, diagram: result.select(current.uuidString), palette: canvasPalette)
      }
    }
  }

  func createStyle(_ value: Style, assign id: UUID? = nil, suggestion: String = "") {
    guard !readOnly, let project else { return }
    let alert = NSAlert()
    alert.messageText = localized("New Style")
    let field = NSTextField(string: suggestion)
    field.frame.size = CGSize(width: 250, height: 24)
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    alert.addButton(withTitle: localized("Create"))
    alert.addButton(withTitle: localized("Cancel")).keyEquivalent = "\u{1b}"
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    attempt {
      var result = try project.savingStyle(value, named: name)
      if let id, let current { result = try result.styled(id, in: current, style: name) }
      try apply(result)
      if id == nil { editingStyle = name }
    }
  }
}

struct StyleSample: View {
  let style: Style
  var large = false
  var body: some View {
    let colors = style.over(standard)
    let line = Color(nsColor: NSColor(rgb: colors.stroke ?? "#6E24CC"))
    VStack(spacing: 6) {
      Text(large ? "UserService" : "Aa").font(.headline)
      if large {
        Divider().overlay(line)
        Text("-repository").monospaced()
        Divider().overlay(line)
        Text("+find()").monospaced()
      }
    }.foregroundStyle(Color(nsColor: NSColor(rgb: colors.text ?? "#19171E")))
      .frame(width: large ? 170 : 44, height: large ? 104 : 30)
      .background(
        Color(nsColor: NSColor(rgb: colors.fill ?? "#FFFFFF")),
        in: RoundedRectangle(cornerRadius: 5)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 5).strokeBorder(
          line, lineWidth: min(8, colors.lineWidth ?? 1.5)))
  }
}

struct StyleLibrary: View {
  @Bindable var editor: Editor
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Picker("", selection: $editor.lineStyles) {
        Text(localized("Objects")).tag(false)
        Text(localized("Relations")).tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      HStack {
        Text(localized("Project styles")).font(.headline)
        Spacer()
        Button {
          editor.createStyle(editor.lineStyles ? linePresets[0].1 : standard)
        } label: {
          Image(systemName: "plus")
        }.disabled(editor.readOnly).help(localized("New Style"))
      }
      ForEach(editor.project?.styleNames ?? [], id: \.self) { name in
        if let style = editor.project?.document.styles?[name],
          (style.arrow != nil) == editor.lineStyles
        {
          Button {
            editor.selection = nil
            editor.editingStyle = name
          } label: {
            HStack {
              if editor.lineStyles {
                ArrowSample(style: style).frame(width: 64)
              } else {
                StyleSample(style: style)
              }
              Text(name).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
            .background(
              editor.editingStyle == name ? Brand.violet.opacity(0.13) : Color.clear,
              in: RoundedRectangle(cornerRadius: 7)
            ).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }
      Divider()
      Text(localized("Presets")).font(.headline)
      ForEach(editor.lineStyles ? linePresets : presets, id: \.0) { name, style in
        Button {
          editor.createStyle(style, suggestion: localized(name))
        } label: {
          HStack {
            if editor.lineStyles {
              ArrowSample(style: style).frame(width: 64)
            } else {
              StyleSample(style: style)
            }
            Text(localized(name))
            Spacer()
            Image(systemName: "plus").foregroundStyle(.secondary)
          }
        }.buttonStyle(.plain).disabled(editor.readOnly)
      }
    }.padding(12)
  }
}

struct StyleDetail: View {
  let editor: Editor
  let name: String
  let style: Style
  @State private var draft: String?
  @State private var sample: Style?
  @State private var deleting = false
  @FocusState private var focused: Bool
  var body: some View {
    Button {
      editor.editingStyle = nil
    } label: {
      Label(localized("Styles"), systemImage: "chevron.left")
    }.buttonStyle(.plain)
    TextField(localized("Name"), text: Binding(get: { draft ?? name }, set: { draft = $0 }))
      .focused($focused)
      .background(CommitOnOutsideClick { rename() }).onSubmit { rename() }.onChange(of: focused) {
        if !focused { rename() }
      }.disabled(editor.readOnly)
    if style.arrow != nil {
      ArrowFields(editor: editor, value: style, base: Style(), id: nil) { next, commit in
        sample = commit ? nil : next
        editor.changeAppearance(commit: commit) {
          try $0.savingStyle(next, named: name, replacing: name)
        }
      }.disabled(editor.readOnly)
    } else {
      StyleSample(style: sample ?? style, large: true).padding(12).frame(maxWidth: .infinity)
    }
    ColorControls(editor: editor, value: style, base: standard, lineOnly: style.arrow != nil) {
      next, commit in
      sample = commit ? nil : next
      if next == style {
        editor.rebuild()
      } else {
        editor.changeAppearance(commit: commit) {
          try $0.savingStyle(next, named: name, replacing: name)
        }
      }
    }.disabled(editor.readOnly)
    Divider()
    Text(localized("Used in")).font(.headline)
    ForEach(editor.project?.diagrams ?? [], id: \.id) { diagram in
      let count = diagram.uses(name)
      if count > 0 {
        Button {
          editor.current = diagram.id
          editor.editingStyle = nil
          editor.stylesTab = false
        } label: {
          HStack {
            Text(diagram.name)
            Spacer()
            Text(String(count))
            Image(systemName: "arrow.up.right")
          }
        }.buttonStyle(.plain)
      }
    }
    Divider()
    Button(localized("Duplicate"), systemImage: "plus.square.on.square") {
      editor.createStyle(style, suggestion: name + " 2")
    }.disabled(editor.readOnly)
    Button(localized("Delete style"), systemImage: "trash", role: .destructive) { deleting = true }
      .disabled(editor.readOnly)
      .alert(localized("Remove style and keep colors on objects?"), isPresented: $deleting) {
        Button(localized("Delete"), role: .destructive) {
          editor.edit { try $0.removingStyle(name) }
          editor.editingStyle = nil
        }
        Button(localized("Cancel"), role: .cancel) {}
      }
  }
  func rename() {
    guard let draft else { return }
    self.draft = nil
    let next = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard name != next, let project = editor.project else { return }
    editor.attempt {
      try editor.apply(project.savingStyle(style, named: next, replacing: name))
      editor.editingStyle = next
    }
  }
}

struct ObjectAppearance: View {
  let editor: Editor
  let diagram: Diagram
  let id: UUID
  let value: Appearance
  var lineOnly: Bool {
    diagram.relations.contains(id)
      || diagram.sequence?.orderedEvents.contains { $0.id == id && $0.kind != .note } == true
  }
  var base: Style { editor.project?.appearanceBase(for: id, in: diagram) ?? standard }
  var body: some View {
    Divider()
    HStack {
      Text(localized("Appearance")).font(.headline)
      Spacer()
      Button {
        set(Appearance(name: value.name))
      } label: {
        Image(systemName: "arrow.counterclockwise")
      }.buttonStyle(.plain).disabled(value.local == Style()).help(localized("Reset"))
    }
    InspectorRow(title: localized("Style")) {
      Menu {
        Button(localized("Default")) { set(Appearance()) }
        ForEach(editor.project?.styleNames ?? [], id: \.self) { name in
          Button(name) { set(Appearance(name: name)) }
        }
        Menu(localized("Presets")) {
          ForEach(lineOnly ? linePresets : presets, id: \.0) { name, style in
            Button(localized(name)) { set(Appearance(local: style)) }
          }
        }
        Divider()
        Button(localized("Save as style…")) {
          var saved = value.local.over(base)
          if lineOnly && saved.arrow == nil { saved.arrow = ArrowStyle() }
          editor.createStyle(saved, assign: id)
        }
        Button(localized("Manage styles")) {
          editor.lineStyles = lineOnly
          editor.stylesTab = true
          editor.editingStyle = value.name
        }
      } label: {
        Text(
          (value.name ?? localized("Default"))
            + (value.local == Style() ? "" : " · " + localized("Modified"))
        ).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    if lineOnly {
      ArrowFields(editor: editor, value: value.local, base: base, id: id) { next, commit in
        if next.arrow?.routing != value.local.arrow?.routing && diagram.type != .sequence {
          editor.changeAppearance(commit: commit) { project in
            try project.applying(Appearance(name: value.name, local: next), to: id, in: diagram.id)
              .changingRoute(id, in: diagram.id) { $0.routing = nil }
          }
        } else {
          set(Appearance(name: value.name, local: next), commit: commit)
        }
      }
    }
    ColorControls(editor: editor, value: value.local, base: base, lineOnly: lineOnly) {
      next, commit in
      set(Appearance(name: value.name, local: next), commit: commit)
    }
    Divider()
  }
  func set(_ next: Appearance, commit: Bool = true) {
    if next == value {
      editor.rebuild()
      return
    }
    editor.changeAppearance(commit: commit) { try $0.applying(next, to: id, in: diagram.id) }
  }
}
