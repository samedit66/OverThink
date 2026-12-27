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
    #expect(editor.connectionTools == (kind == .sequence ? editor.connectionKinds : []))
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
              editor.elementKinds.count + editor.connectionTools.count + (kind == .sequence ? 2 : 1)
            )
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

@MainActor @Test func classMenuFitsCanvasAndKeepsArrowAccessible() throws {
  #expect(Set(MenuEdge.classKinds) == Set(Relation.Kind.allCases))
  let area = CGRect(x: 8, y: 64, width: 850, height: 480)
  let anchor = CGPoint(x: 440, y: 260)
  let obstacle = CGRect(x: 310, y: 102, width: 210, height: 140)
  let size = CGSize(width: 310, height: 118)
  let origin = ArrowMenu.origin(near: anchor, size: size, within: area, avoiding: [obstacle])
  let rect = CGRect(origin: origin, size: size)
  #expect(area.contains(rect))
  #expect(!rect.intersects(obstacle))
  #expect(!rect.contains(anchor))
  let narrow = CGRect(x: 8, y: 64, width: 724, height: 388)
  let expanded = CGSize(width: 310, height: 250)
  let nodes = [
    CGRect(x: 25, y: 178, width: 176, height: 102), CGRect(x: 530, y: 178, width: 176, height: 102),
  ]
  let placed = ArrowMenu.origin(
    near: CGPoint(x: 365, y: 229), size: expanded, within: narrow, avoiding: nodes)
  #expect(!nodes.contains { $0.intersects(CGRect(origin: placed, size: expanded)) })
  for p in [CGPoint.zero, CGPoint(x: 910, y: 700)] {
    let clamped = ArrowMenu.origin(near: p, size: size, within: area, avoiding: [])
    #expect(area.contains(CGRect(origin: clamped, size: size)))
  }
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Demo", kind: .class)
  let sheet = empty.diagrams[0].id
  let project = try empty.adding("Customer", kind: "class", in: sheet).adding(
    "Order", kind: "class", in: sheet)
  editor.reset(project, file: nil)
  try editor.connect(
    project, from: editor.elements[0].id, to: editor.elements[1].id, kind: "directedAssociation",
    diagram: sheet)
  let edge = try #require(editor.project?.document.model.relations.first)
  let diagram = try #require(editor.diagram)
  let current = try #require(editor.project)
  let selected = try #require(
    MenuEdge(edge.id, project: current, diagram: diagram))
  let menu = ArrowMenu(editor: editor, diagram: diagram, edge: selected, anchor: anchor)
  let host = NSHostingController(rootView: menu)
  let fit = host.sizeThatFits(in: editor.viewport)
  #expect(fit.width == 310)
  #expect(fit.height <= 135)
}
