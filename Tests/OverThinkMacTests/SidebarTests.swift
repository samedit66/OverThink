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

@MainActor @Test func fitOrderModelBelowFloatingTools() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let project = try Project(data: Data(contentsOf: root.appending(path: "Examples/Orders.ot")))
  let editor = Editor()
  defer { editor.discardProject() }
  editor.reset(project, file: nil)
  editor.viewport = CGSize(width: 781, height: 596)
  editor.fit()
  let frame = try #require(editor.preview?.contentBounds).offsetBy(
    dx: editor.offset.width, dy: editor.offset.height)
  let edge =
    ToolPosition(rawValue: UserDefaults.standard.string(forKey: "toolPosition") ?? "") ?? .top
  #expect(editor.zoom == 1)
  #expect(frame.minX >= (edge == .left ? 64 : 16))
  #expect(frame.maxX <= editor.viewport.width - (edge == .right ? 64 : 16))
  #expect(frame.minY >= (edge == .top ? 64 : 16))
  #expect(frame.maxY <= editor.viewport.height - (edge == .bottom ? 64 : 16))
  if edge == .top { #expect(frame.minY <= 65) }
}

@MainActor @Test func floatingPaletteFitsEveryDiagramAndEdge() throws {
  for kind in [Diagram.Kind.class, .activity, .sequence, .useCase] {
    let editor = Editor()
    defer { editor.discardProject() }
    editor.reset(try Project.empty().addingDiagram("Test", kind: kind), file: nil)
    for vertical in [false, true] {
      let grid = ToolGrid(
        editor: editor, vertical: vertical, canvas: .zero, dragging: GestureState(initialValue: nil)
      )
      let host = NSHostingController(rootView: grid)
      for length: CGFloat in [300, 1050] {
        let bounds = CGSize(width: vertical ? 60 : length, height: vertical ? length : 60)
        let size = host.sizeThatFits(in: bounds)
        #expect(size.width <= bounds.width && size.height <= bounds.height)
        #expect((vertical ? size.width : size.height) == 40)
        if length == 1050 {
          #expect(
            (vertical ? size.height : size.width) >= CGFloat(
              editor.elementKinds.count + editor.connectionKinds.count + 2) * 32)
        }
      }
    }
  }
}
