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
