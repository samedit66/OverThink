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
    #expect(editor.connectionTools == (kind == .class ? [] : editor.connectionKinds))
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
              editor.elementKinds.count + editor.connectionTools.count + (kind == .class ? 1 : 2))
              * 32)
        }
      }
    }
  }
}

@MainActor @Test func compactInspectorCoversEveryDiagramKind() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let editor = Editor()
  defer { editor.discardProject() }
  for file in ["Shop", "Checkout"] {
    let source = try Project(
      data: Data(contentsOf: root.appending(path: "Examples/" + file + ".ot")))
    for diagram in source.diagrams {
      let project = try source.addingNote("Comment", in: diagram.id)
      editor.reset(project, file: nil)
      editor.current = diagram.id
      let note = try #require(editor.diagram?.notes?.last)
      let view = Inspector(editor: editor, expanded: .constant(true))
      func check() {
        #expect(view.hasContent)
        let size = NSHostingController(rootView: view).sizeThatFits(
          in: CGSize(width: 225, height: 500))
        #expect(size.width <= 225)
      }
      editor.selectObjects([note.id])
      check()
      if let first = editor.elements.first {
        editor.selection = first.id
        check()
      }
      if let relation = diagram.relations.first ?? diagram.sequence?.orderedEvents.first?.id {
        editor.selection = nil
        editor.selectedConnection = relation
        check()
      }
    }
  }
}
