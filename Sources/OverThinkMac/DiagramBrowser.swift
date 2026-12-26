import OverThinkCore
import SwiftUI

extension Diagram.Kind {
  var symbol: String {
    switch self {
    case .class: "square.stack.3d.up"
    case .sequence: "arrow.left.arrow.right"
    case .activity: "arrow.triangle.branch"
    case .useCase: "oval"
    }
  }

  var titleKey: String {
    switch self {
    case .class: "Class Diagram"
    case .sequence: "Sequence Diagram"
    case .activity: "Activity Diagram"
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
  var body: some View {
    ForEach(editor.project?.diagrams ?? [], id: \.id) { diagram in
      DiagramRow(editor: editor, diagram: diagram)
    }
    if !editor.viewOnly {
      Button("Диаграмма", systemImage: "plus") { editor.chooseDiagramKind() }
        .buttonStyle(.plain).foregroundStyle(.secondary).padding(6)
        .disabled(editor.readOnly)
        .contextMenu {
          ForEach(Diagram.Kind.allCases, id: \.self) { kind in
            Button(localized(kind.titleKey), systemImage: kind.symbol) { begin(kind) }
          }
        }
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
    }
  }

  private func begin(_ kind: Diagram.Kind) {
    guard editor.project != nil, !editor.readOnly else { return }
    name = ""
    editor.editingDiagram = .create(kind)
  }
}
