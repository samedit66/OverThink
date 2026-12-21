import OverThinkCore
import SwiftUI

extension Diagram.Kind {
  var symbol: String {
    switch self {
    case .class: "square.stack.3d.up"
    case .sequence: "arrow.left.arrow.right"
    case .useCase: "oval"
    }
  }

  var titleKey: String {
    switch self {
    case .class: "Class Diagram"
    case .sequence: "Sequence Diagram"
    case .useCase: "Use Case Diagram"
    }
  }
}

enum DiagramEdit: Equatable {
  case choose
  case create(Diagram.Kind)
  case rename(UUID)
}

extension Editor {
  func chooseDiagramKind() {
    guard project != nil, !readOnly else { return }
    stylesTab = false
    editingDiagram = .choose
  }

  func finishDiagram(_ kind: Diagram.Kind, name: String) {
    guard editingDiagram == .create(kind) else { return }
    editingDiagram = nil
    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let project, !readOnly, !value.isEmpty else { return }
    attempt {
      let next = try project.addingDiagram(value, kind: kind)
      try apply(next)
      current = next.diagrams.last?.id
    }
  }
}

struct DiagramBrowser: View {
  let editor: Editor
  @State private var name = ""
  @State private var hovered: Diagram.Kind?

  var body: some View {
    HStack(spacing: 4) {
      ForEach(Diagram.Kind.allCases, id: \.self) { kind in
        Button {
          begin(kind)
        } label: {
          Image(systemName: kind.symbol).font(.system(size: 17))
            .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(localized(kind.titleKey))
        .background(
          Brand.violet.opacity(hovered == kind ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 6)
        )
        .onHover { inside in
          if inside { hovered = kind } else if hovered == kind { hovered = nil }
        }
      }
    }
    .disabled(editor.project == nil || editor.readOnly)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .topLeading) {
      if let hovered {
        Text(localized(hovered.titleKey))
          .font(.callout).fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 8).padding(.vertical, 5)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
          .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
          .offset(y: 34).allowsHitTesting(false).accessibilityHidden(true)
      }
    }
    .zIndex(1)
    .padding(.horizontal, 12).padding(.bottom, 6)
    .task(id: editor.editingDiagram) {
      guard editor.editingDiagram == .choose else { return }
      let menu = NSMenu()
      var selection: Diagram.Kind?
      for kind in Diagram.Kind.allCases {
        let item = MenuAction(kind.titleKey) { selection = kind }
        item.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)
        menu.addItem(item)
      }
      // Create the text field only after menu tracking has returned keyboard focus.
      menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
      guard editor.editingDiagram == .choose else { return }
      editor.editingDiagram = nil
      if let selection { begin(selection) }
    }
    if case .create(let kind) = editor.editingDiagram {
      HStack {
        Image(systemName: kind.symbol)
        InlineNameField(
          title: localized("Name"), text: $name,
          commit: { editor.finishDiagram(kind, name: name) },
          cancel: { editor.editingDiagram = nil })
      }.padding(.horizontal, 16).padding(.bottom, 6)
    }
    GeometryReader { viewport in
      ScrollViewReader { reader in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(editor.project?.diagrams ?? [], id: \.id) { diagram in
              DiagramRow(editor: editor, diagram: diagram)
            }
          }.padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
            .background {
              Color.clear.contentShape(Rectangle()).contextMenu {
                if editor.project != nil, !editor.readOnly {
                  ForEach(Diagram.Kind.allCases, id: \.self) { kind in
                    Button(localized(kind.titleKey), systemImage: kind.symbol) { begin(kind) }
                  }
                }
              }
            }
        }
        .onChange(of: editor.current) {
          if let id = editor.current { reader.scrollTo(id) }
        }
      }
    }
    .onDisappear { editor.editingDiagram = nil }
  }

  private func begin(_ kind: Diagram.Kind) {
    guard editor.project != nil, !editor.readOnly else { return }
    hovered = nil
    name = ""
    editor.editingDiagram = .create(kind)
  }
}
