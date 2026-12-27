import AppKit
import OverThinkCore
import Testing

@testable import OverThinkMac

@MainActor private final class LinkCanvas {
  let editor = Editor()
  let board = Board(frame: CGRect(x: 0, y: 0, width: 1100, height: 600))
  let start, end: CGPoint
  let suite = UUID().uuidString

  init(_ type: Diagram.Kind, _ first: String, _ second: String) throws {
    let empty = try Project.empty().addingDiagram("Demo", kind: type)
    let id = empty.diagrams[0].id
    let project = try empty.adding("Client", kind: first, in: id, at: CGPoint(x: 40, y: 60))
      .adding("Service", kind: second, in: id, at: CGPoint(x: 420, y: 140))
    editor.reset(project, file: nil)
    board.connectionDefaults = try #require(UserDefaults(suiteName: suite))
    let source = editor.elements[0].id
    let target = editor.elements[1].id
    editor.selection = source
    let a = project.connectionFrame(try #require(editor.preview?.frames[source]), for: source)
    let b = try #require(editor.preview?.frames[target])
    if type == .sequence {
      start = CGPoint(x: a.midX, y: a.maxY + 22)
      end = CGPoint(x: b.midX, y: start.y)
    } else {
      start = CGPoint(x: a.maxX, y: a.midY)
      end = CGPoint(x: b.midX, y: b.midY)
    }
  }

  func close() {
    board.cancelHover()
    board.connectionDefaults.removePersistentDomain(forName: suite)
    editor.discardProject()
  }

  func send(_ type: NSEvent.EventType, _ p: CGPoint, flags: NSEvent.ModifierFlags = []) throws {
    board.state = CanvasView(
      editor: editor, preview: editor.preview, selection: editor.selectedObjects,
      selectedConnection: editor.selectedConnection, zoom: 1.5, offset: .zero)
    let point = board.convert(CGPoint(x: p.x * 1.5, y: p.y * 1.5), to: nil)
    let event = try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: flags, timestamp: 0,
        windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    switch type {
    case .mouseMoved: board.mouseMoved(with: event)
    case .leftMouseDown: board.mouseDown(with: event)
    case .leftMouseDragged: board.mouseDragged(with: event)
    case .leftMouseUp: board.mouseUp(with: event)
    default: break
    }
  }
}

@MainActor @Test func markerGesturesAcrossDiagrams() throws {
  for (type, first, second, expected) in [
    (Diagram.Kind.class, "class", "interface", "directedAssociation"),
    (.activity, "initial", "action", "controlFlow"),
    (.useCase, "actor", "useCase", "association"),
    (.useCase, "useCase", "useCase", "include"),
    (.useCase, "actor", "actor", "generalization"),
    (.sequence, "actor", "participant", "synchronous"),
  ] {
    for drag in [false, true] {
      let canvas = try LinkCanvas(type, first, second)
      defer { canvas.close() }
      let editor = canvas.editor
      try canvas.send(.leftMouseDown, canvas.start)
      #expect(editor.quickLink != nil)
      if !drag { try canvas.send(.leftMouseUp, canvas.start) }
      try canvas.send(drag ? .leftMouseDragged : .mouseMoved, canvas.end)
      #expect(!editor.dirty)
      #expect(canvas.board.hoverTask == nil)
      if !drag { try canvas.send(.leftMouseDown, canvas.end) }
      try canvas.send(.leftMouseUp, canvas.end)
      let id = try #require(editor.selectedConnection)
      #expect(editor.quickLink == nil)
      #expect(editor.error == nil)
      if type == .sequence {
        #expect(editor.diagram?.sequence?.events.first?.kind.rawValue == expected)
        #expect(editor.captionEdit?.id == id)
        editor.captionEdit?.text = "login()"
        editor.finishCaption(id)
        #expect(editor.diagram?.sequence?.events.first?.text == "login()")
      } else {
        let project = try #require(editor.project)
        let actual =
          project.links[id]?.kind.rawValue ?? project.document.model.relations.first?.kind.rawValue
        #expect(actual == expected)
        #expect(editor.diagram?.route(id).source?.side == .right)
        #expect(editor.diagram?.route(id).target != nil)
      }
    }
  }
}

@MainActor @Test func markerHoverNeedsStableTarget() async throws {
  let canvas = try LinkCanvas(.activity, "action", "final")
  defer { canvas.close() }
  canvas.board.connectionDefaults.set(true, forKey: "connectOnHover")
  try canvas.send(.leftMouseDown, canvas.start)
  try canvas.send(.leftMouseUp, canvas.start)
  try canvas.send(.mouseMoved, canvas.end)
  #expect(canvas.board.hoverTarget != nil)
  try canvas.send(.mouseMoved, .zero)
  #expect(canvas.board.hoverTarget == nil)
  #expect(!canvas.editor.dirty)
  try canvas.send(.mouseMoved, canvas.end)
  await canvas.board.hoverTask?.value
  #expect(canvas.editor.diagram?.relations.count == 1)
  #expect(canvas.editor.quickLink == nil)
}

@MainActor @Test func invalidMarkerDropsCancel() throws {
  let canvas = try LinkCanvas(.activity, "action", "initial")
  defer { canvas.close() }
  for destination in [canvas.end, CGPoint.zero] {
    try canvas.send(.leftMouseDown, canvas.start)
    try canvas.send(.leftMouseDragged, destination)
    try canvas.send(.leftMouseUp, destination)
    #expect(canvas.editor.quickLink == nil)
    #expect(!canvas.editor.dirty)
  }
}

@MainActor @Test func hoverNeverCommitsAnActiveDragOrCancelledTool() async throws {
  let canvas = try LinkCanvas(.sequence, "participant", "participant")
  defer { canvas.close() }
  canvas.board.connectionDefaults.set(true, forKey: "connectOnHover")
  try canvas.send(.leftMouseDown, canvas.start)
  try canvas.send(.leftMouseDragged, canvas.end)
  #expect(canvas.board.hoverTask == nil)
  try canvas.send(.leftMouseUp, .zero)
  #expect(!canvas.editor.dirty)
  try canvas.send(.leftMouseDown, canvas.start)
  try canvas.send(.leftMouseUp, canvas.start)
  try canvas.send(.mouseMoved, canvas.end)
  let task = try #require(canvas.board.hoverTask)
  canvas.editor.connectionTool = nil
  await task.value
  #expect(!canvas.editor.dirty)
}

@MainActor @Test func sharedClassMarkerCanStartAnotherEdge() throws {
  let canvas = try LinkCanvas(.class, "class", "class")
  defer { canvas.close() }
  let editor = canvas.editor
  let id = try #require(editor.current)
  let source = editor.elements[0].id
  let receiver = editor.elements[1].id
  let project = try #require(editor.project)
  let withEdge = try project.connecting(source, receiver, kind: "dependency", label: "", in: id)
  let first = try #require(withEdge.diagrams[0].relations.first)
  editor.reset(
    try withEdge.changingRoute(first, in: id) { $0.source = OverThinkCore.Anchor(.right) },
    file: nil)
  editor.selection = source
  try canvas.send(.leftMouseDown, canvas.start)
  try canvas.send(.leftMouseDragged, canvas.end)
  try canvas.send(.leftMouseUp, canvas.end)
  #expect(editor.diagram?.relations.count == 2)
  #expect(editor.diagram?.route(first).source?.side == .right)
}

@MainActor @Test func classBorderDragSkipsTypeDialog() throws {
  let canvas = try LinkCanvas(.class, "class", "interface")
  defer { canvas.close() }
  canvas.editor.selection = nil
  let start = CGPoint(x: canvas.start.x - 3, y: canvas.start.y + 22)
  try canvas.send(.leftMouseDown, start)
  try canvas.send(.leftMouseDragged, canvas.end)
  try canvas.send(.leftMouseUp, canvas.end)
  #expect(canvas.editor.action == nil)
  let id = try #require(canvas.editor.selectedConnection)
  #expect(canvas.editor.project?.document.model.relations.first?.kind == .directedAssociation)
  #expect(canvas.editor.diagram?.route(id).source?.side == .right)
}

@MainActor @Test func subjectArrowMenuAfterCreation() throws {
  for (type, first, second, kinds) in [
    (Diagram.Kind.activity, "initial", "action", ["controlFlow"]),
    (.activity, "action", "action", ["controlFlow"]),
    (.useCase, "actor", "useCase", ["association"]),
    (.useCase, "useCase", "useCase", ["include", "extend", "generalization"]),
  ] {
    let canvas = try LinkCanvas(type, first, second)
    defer { canvas.close() }
    let editor = canvas.editor
    var start = canvas.start
    if first == "action" || first == "useCase" {
      editor.selection = nil
      start = CGPoint(x: start.x - 3, y: start.y + 12)
    }
    try canvas.send(.leftMouseDown, start)
    try canvas.send(.leftMouseDragged, canvas.end)
    try canvas.send(.leftMouseUp, canvas.end)
    #expect(editor.action == nil)
    let id = try #require(editor.selectedConnection)
    let project = try #require(editor.project)
    let diagram = try #require(editor.diagram)
    let edge = try #require(MenuEdge(id, project: project, diagram: diagram))
    #expect(edge.choices == kinds)
    #expect(edge.canReverse == (first != "initial"))
    if first == "useCase" {
      let changed = try edge.changingKind("extend", in: diagram.id, project: project)
      #expect(changed.links[id]?.kind == .extend)
      #expect(changed.diagrams[0].route(id).source?.side == diagram.route(id).source?.side)
    }
  }
}

@MainActor @Test func nestedMessageGestures() throws {
  let canvas = try LinkCanvas(.sequence, "actor", "participant")
  defer { canvas.close() }
  let editor = canvas.editor
  let base = try #require(editor.project)
  let sheet = try #require(editor.current)
  let full = try base.adding("DB", kind: "database", in: sheet, at: CGPoint(x: 760, y: 0))
  editor.reset(full, file: nil)
  let ids = editor.elements.map(\.id)
  func send(_ a: CGPoint, _ b: CGPoint, _ name: String, drag: Bool = false) throws {
    try canvas.send(.leftMouseDown, a)
    #expect(editor.quickLink != nil)
    if !drag { try canvas.send(.leftMouseUp, a) }
    try canvas.send(drag ? .leftMouseDragged : .mouseMoved, b)
    if !drag { try canvas.send(.leftMouseDown, b) }
    try canvas.send(.leftMouseUp, b)
    let id = try #require(editor.captionEdit?.id)
    editor.captionEdit?.text = name
    editor.finishCaption(id)
  }
  func center(_ i: Int) throws -> CGPoint {
    let rect = try #require(editor.preview?.activations[i].frame)
    return CGPoint(x: rect.midX, y: rect.midY)
  }
  try send(canvas.start, canvas.end, "refresh()")
  let database = try #require(editor.preview?.frames[ids[2]])
  try send(try center(0), CGPoint(x: database.midX, y: database.midY), "findUser()", drag: true)
  try send(try center(1), try center(0), "user")
  try send(try center(1), try center(0), "user", drag: true)
  #expect(editor.preview?.activations.count == 2)
  #expect(
    editor.diagram?.sequence?.events.map(\.kind) == [
      .synchronous, .synchronous, .reply, .deactivate,
    ])
  try send(try center(0), canvas.start, "token", drag: true)
  #expect(
    editor.diagram?.sequence?.events.compactMap(\.text) == [
      "refresh()", "findUser()", "user", "token",
    ])
  let db = try #require(editor.preview?.activations[1])
  let handle = CGPoint(x: db.frame.midX, y: db.frame.maxY)
  let moved = CGPoint(x: handle.x, y: handle.y + 30)
  try canvas.send(.leftMouseDown, handle)
  try canvas.send(.leftMouseDragged, moved)
  #expect(canvas.board.dragPreview?.activations[1].frame.maxY == moved.y)
  try canvas.send(.leftMouseUp, moved)
  #expect(editor.preview?.activations[1].frame.maxY == moved.y)
  let updated = try #require(editor.preview?.activations[1])
  editor.startMessage(updated, force: true)
  try canvas.send(.leftMouseDown, try center(0))
  try canvas.send(.leftMouseUp, canvas.start)
  #expect(editor.preview?.activations.count == 3)
  #expect(editor.preview?.activations.last?.parent == db.id)
}

@MainActor @Test func dragPackageByTab() throws {
  let canvas = try LinkCanvas(.class, "class", "class")
  defer { canvas.close() }
  let editor = canvas.editor
  let base = try #require(editor.project)
  let d = base.diagrams[0].id
  let box = Container(id: UUID(), name: "Test", x: 10, y: 10, width: 340, height: 220)
  editor.reset(try base.framing(box, in: d), file: nil)
  let start = CGPoint(x: 38, y: 24)
  let end = CGPoint(x: 68, y: 64)
  try canvas.send(.leftMouseDown, start)
  #expect(editor.selection == box.id)
  try canvas.send(.leftMouseDragged, end)
  try canvas.send(.leftMouseUp, end)
  #expect(editor.preview?.containerFrames[box.id]?.minX == 40)
  #expect(editor.diagram?.nodes.first?.container == box.id)
  #expect(editor.diagram?.nodes.first?.x == 70)
}

@MainActor @Test func dragClassBetweenPackages() throws {
  let canvas = try LinkCanvas(.class, "class", "class")
  defer { canvas.close() }
  let editor = canvas.editor
  let base = try #require(editor.project)
  let d = base.diagrams[0].id
  let left = Container(id: UUID(), name: "Orders", x: 10, y: 10, width: 320, height: 320)
  let right = Container(id: UUID(), name: "Billing", x: 390, y: 10, width: 320, height: 320)
  let project = try base.framing(left, in: d).framing(right, in: d)
  let diagram = project.diagrams[0]
  let id = diagram.nodes[0].elementId
  let start = CGPoint(x: 90, y: 82)
  let end = CGPoint(x: 380, y: 96)
  for (keep, toggle) in [(false, false), (true, false), (true, true)] {
    editor.reset(project, file: nil)
    editor.keepPackage = toggle
    try canvas.send(.leftMouseDown, start)
    try canvas.send(.leftMouseDragged, end)
    let drop = try #require(canvas.board.movement?.packageDrop(for: id, in: diagram))
    #expect(drop.target?.id == (toggle ? left.id : right.id))
    if !toggle {
      let other = try #require(editor.preview?.frames[diagram.nodes[1].elementId])
      #expect(!drop.landing.intersects(other))
    }
    try canvas.send(.leftMouseUp, end, flags: keep && !toggle ? .option : [])
    #expect(editor.diagram?.nodes.first?.container == (keep ? left.id : right.id))
    #expect(editor.preview?.frames[id] == (keep ? drop.frame : drop.landing))
  }
}
