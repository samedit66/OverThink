import OverThinkCore
import SwiftUI

struct SectionEdit: Identifiable {
  let id = UUID()
  var growth: CGFloat = 0
  let owner, revision: UUID
  let operations: Bool
  let frame: CGRect
  let original: String
  let initialText: String
  let cursor: String.Index

  @MainActor init(
    editor: Editor, project: Project, item: Classifier, section: Compartment, point: CGPoint,
    append: Bool = false
  ) {
    owner = item.id
    revision = editor.revision
    frame = section.frame
    let methods = section.kind == .operation
    operations = methods
    let members = (item.members ?? []).filter { $0.kind == section.kind }
    let lines = members.map(project.signature)
    let text = lines.joined(separator: "\n")
    original = text
    initialText = append && !text.isEmpty ? text + "\n" : text
    if !append, methods, let row = section.member(at: point),
      let index = members.firstIndex(where: { $0.id == row })
    {
      cursor = text.index(
        text.startIndex, offsetBy: lines.prefix(index).reduce(0) { $0 + $1.count + 1 })
    } else {
      cursor = initialText.endIndex
    }
  }
}

extension Editor {
  @discardableResult func startSection(_ owner: UUID, kind: Member.Kind, at point: CGPoint? = nil)
    -> Bool
  {
    guard !readOnly, kind != .literal, let project,
      let item = project.document.model.classes.first(where: { $0.id == owner }),
      let section = preview?.compartments[owner]?.first(where: { $0.kind == kind })
    else { return false }
    selection = owner
    sectionEdit = SectionEdit(
      editor: self, project: project, item: item, section: section, point: point ?? .zero,
      append: point == nil)
    return true
  }
}

struct SectionCanvas: View, Animatable {
  let editor: Editor
  var growth: CGFloat
  nonisolated var animatableData: CGFloat {
    get { growth }
    set { growth = newValue }
  }

  private var preview: OverThinkCore.Preview? {
    guard let draft = editor.sectionEdit, let base = editor.preview,
      let project = editor.project, let diagram = editor.diagram
    else { return editor.routePreview ?? editor.preview }
    return
      (try? base.expandingSection(
        of: draft.owner, operations: draft.operations, by: growth,
        project: project, diagram: diagram)) ?? base
  }

  var body: some View {
    let preview = self.preview
    CanvasView(
      editor: editor, preview: preview, selection: editor.selectedObjects,
      selectedConnection: editor.selectedConnection, zoom: editor.zoom, offset: editor.offset
    )
    .overlay { ConnectionLights(editor: editor, preview: preview) }
    .overlay(alignment: .topLeading) {
      if let draft = editor.sectionEdit {
        SectionOverlay(editor: editor, draft: draft, growth: growth).id(draft.id)
      }
    }
    .clipped()
  }
}

struct SectionOverlay: View {
  let growth: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let editor: Editor
  let draft: SectionEdit
  @State private var text: String
  @State private var selection: TextSelection?
  @State private var failure: String?
  @FocusState private var focused: Bool

  init(editor: Editor, draft: SectionEdit, growth: CGFloat) {
    self.growth = growth
    self.editor = editor
    self.draft = draft
    _text = State(initialValue: draft.initialText)
    _selection = State(initialValue: TextSelection(insertionPoint: draft.cursor))
  }

  var body: some View {
    let scale = editor.zoom
    let rect = draft.frame
    let width = rect.width * scale
    let font = Font.system(size: 14 * scale, design: .monospaced)
    let accent = failure == nil ? Brand.violet : Color.red
    VStack(alignment: .leading, spacing: 0) {
      TextEditor(text: $text, selection: $selection)
        .font(font)
        .scrollContentBackground(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .focused($focused)
        .accessibilityLabel(localized(draft.operations ? "Operations" : "Attributes"))
        .onChange(of: text) { failure = nil }
        .onExitCommand { editor.sectionEdit = nil }
        .onKeyPress(.return, phases: .down) { key in
          guard key.modifiers.contains(.command) else { return .ignored }
          save()
          return .handled
        }
      if let failure {
        Text(failure).foregroundStyle(.red).font(.caption).lineLimit(2).help(failure)
          .padding(.horizontal, 4)
      }
    }
    .padding(5 * scale)
    .frame(width: width, height: (rect.height + growth) * scale)
    .background(Color(nsColor: .textBackgroundColor))
    .background {
      // Measure soft wraps without inserting line breaks into the signatures.
      Text(verbatim: text + "\nM")
        .font(font)
        .frame(width: max(1, width - 10 * scale - 12), alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, failure == nil ? 0 : 32)
        .hidden()
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height / scale
        } action: { height in
          resize(height)
        }
    }
    .overlay(accent.opacity(0.055).allowsHitTesting(false))
    .overlay(Rectangle().strokeBorder(accent, lineWidth: 1.5).allowsHitTesting(false))
    .clipped()
    .background(CommitOnOutsideClick.validating(save))
    .offset(x: rect.minX * scale + editor.offset.width, y: rect.minY * scale + editor.offset.height)
    .task {
      await Task.yield()
      if !Task.isCancelled { focused = true }
    }
  }

  private func resize(_ height: CGFloat) {
    guard editor.sectionEdit?.id == draft.id else { return }
    let target = max(22, ceil(height) + 16 - draft.frame.height)
    guard target != editor.sectionEdit?.growth else { return }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
      editor.sectionEdit?.growth = target
    }
  }

  private func highlight(_ line: Int) {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    guard lines.indices.contains(line - 1) else { return }
    let value = lines[line - 1]
    selection = TextSelection(range: value.startIndex..<value.endIndex)
    focused = true
  }

  @discardableResult private func save() -> Bool {
    guard editor.sectionEdit?.id == draft.id else { return true }
    if text != draft.original && text != draft.initialText {
      guard editor.revision == draft.revision, !editor.readOnly, let project = editor.project else {
        failure = localized("The project changed. Copy your edits before closing.")
        return false
      }
      do {
        guard
          try editor.applyMembers(
            text, project: project, owner: draft.owner, operations: draft.operations)
        else { return false }
      } catch {
        failure = errorMessage(error)
        if let line = (error as? ProjectError)?.signatureLine { highlight(line) }
        return false
      }
    }
    editor.sectionEdit = nil
    return true
  }
}
