import AppKit
import OverThinkCore
import SwiftUI
import Testing

@testable import OverThinkMac

@MainActor @Test func connectionInspectorFitsSidebar() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let project = try Project(data: Data(contentsOf: root.appending(path: "Examples/Arrows.ot")))
  let editor = Editor()
  defer { editor.discardProject() }
  editor.reset(project, file: nil)
  editor.selectedConnection = try #require(editor.diagram?.relations.first)
  for width: CGFloat in [225, 280, 440] {
    let inspector = Inspector(editor: editor, expanded: .constant(false)).environment(
      \.compactInspector, width < 280)
    let controller = NSHostingController(rootView: inspector)
    let size = controller.sizeThatFits(in: CGSize(width: width, height: 400))
    #expect(size.width <= width)
  }
}

@MainActor @Test func compactClassInspectorFitsPrototype() throws {
  var project = try Project.empty().addingDiagram("Orders", kind: .class)
  let sheet = project.diagrams[0].id
  project = try project.adding("Product", kind: "class", in: sheet)
  let id = try #require(project.diagrams[0].nodes.first?.elementId)
  project = try project.addingMembers("-sku: String\n-price: Decimal\n+changePrice()", to: id)
  let editor = Editor()
  defer { editor.discardProject() }
  editor.reset(project, file: nil)
  editor.selection = id
  let view = Inspector(editor: editor, expanded: .constant(true))
  let controller = NSHostingController(rootView: view)
  for width: CGFloat in [225, 242, 440] {
    let size = controller.sizeThatFits(in: CGSize(width: width, height: 596))
    #expect(size.width <= width)
  }
}
