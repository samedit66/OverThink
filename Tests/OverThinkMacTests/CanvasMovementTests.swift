import AppKit
import OverThinkCore
import Testing

@testable import OverThinkMac

@MainActor @Test func marqueeAndGroupDrag() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Demo", kind: .class)
  let id = empty.diagrams[0].id
  let project = try empty.adding("A", kind: "class", in: id, at: .zero)
    .adding("B", kind: "class", in: id, at: CGPoint(x: 300, y: 0))
    .adding("C", kind: "class", in: id, at: CGPoint(x: 600, y: 0))
  editor.reset(project, file: nil)
  let ids = editor.elements.map(\.id)
  let board = Board(frame: CGRect(x: 0, y: 0, width: 1800, height: 800))
  func refresh() {
    board.state = CanvasView(
      editor: editor, preview: editor.preview, selection: editor.selectedObjects,
      selectedConnection: nil, zoom: 2, offset: CGSize(width: 50, height: 60))
  }
  func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, shift: Bool = false) throws
    -> NSEvent
  {
    let point = board.convert(CGPoint(x: x * 2 + 50, y: y * 2 + 60), to: nil)
    return try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: shift ? .shift : [],
        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
  }
  refresh()
  board.mouseDown(with: try event(.leftMouseDown, 510, 150))
  board.mouseDragged(with: try event(.leftMouseDragged, -10, -10))
  board.mouseUp(with: try event(.leftMouseUp, -10, -10))
  #expect(editor.group == [ids[0], ids[1]])
  #expect(!editor.dirty)
  refresh()
  let undo = UndoManager()
  editor.undoManager = undo
  undo.groupsByEvent = false
  undo.beginUndoGrouping()
  board.mouseDown(with: try event(.leftMouseDown, 40, 40))
  board.mouseDragged(with: try event(.leftMouseDragged, 60, 60))
  board.mouseDragged(with: try event(.leftMouseDragged, 80, 90))
  #expect(!editor.dirty)
  board.mouseUp(with: try event(.leftMouseUp, 80, 90))
  undo.endUndoGrouping()
  #expect(editor.preview?.frames[ids[0]]?.origin == CGPoint(x: 40, y: 50))
  #expect(editor.preview?.frames[ids[1]]?.origin == CGPoint(x: 340, y: 50))
  #expect(editor.preview?.frames[ids[2]]?.origin == CGPoint(x: 600, y: 0))
  undo.undo()
  #expect(editor.preview?.frames[ids[0]]?.origin == .zero)
  #expect(editor.group == [ids[0], ids[1]])
  refresh()
  board.mouseDown(with: try event(.leftMouseDown, 40, 40, shift: true))
  board.mouseUp(with: try event(.leftMouseUp, 40, 40, shift: true))
  #expect(editor.selection == ids[1])
  board.mouseDown(with: try event(.leftMouseDown, 40, 40, shift: true))
  board.mouseUp(with: try event(.leftMouseUp, 40, 40, shift: true))
  refresh()
  board.mouseDown(with: try event(.leftMouseDown, 40, 40))
  board.mouseDragged(with: try event(.leftMouseDragged, 100, 100))
  let escape = try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1B}",
      charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
  board.keyDown(with: escape)
  board.mouseUp(with: try event(.leftMouseUp, 100, 100))
  #expect(editor.selectedObjects.isEmpty)
  #expect(editor.preview?.frames[ids[0]]?.origin == .zero)
  #expect(!editor.dirty)
}

@Test func groupRoutesAndNotes() throws {
  let empty = try Project.empty().addingDiagram("Demo", kind: .class)
  let id = empty.diagrams[0].id
  let nodes = try empty.adding("A", kind: "class", in: id, at: .zero)
    .adding("B", kind: "class", in: id, at: CGPoint(x: 400, y: 0))
    .adding("C", kind: "class", in: id, at: CGPoint(x: 800, y: 0))
  let ids = nodes.elements(in: nodes.diagrams[0]).map(\.id)
  let connected = try nodes.connecting(ids[0], ids[1], kind: "association", label: "AB", in: id)
    .connecting(ids[1], ids[2], kind: "association", label: "BC", in: id)
    .addingNote("Note", in: id, at: CGPoint(x: 30, y: 200), anchor: ids[0])
  let edges = connected.diagrams[0].relations
  let project = try connected.changingRoute(edges[0], in: id) {
    $0.points = [.init(x: 250, y: 120)]
  }
  let diagram = project.diagrams[0]
  let note = try #require(diagram.notes?.first?.id)
  let base = try OverThinkCore.Preview(project: project, diagram: diagram)
  let move = CanvasMove([ids[0], ids[1], note], by: CGSize(width: 20, height: 40), from: base)
  let live = try move.preview(in: diagram, project: project)
  let result = try move.apply(to: project, in: id)
  let final = try OverThinkCore.Preview(project: result, diagram: result.diagrams[0])
  #expect(live.frames == final.frames)
  #expect(live.noteFrames[note]?.origin == CGPoint(x: 50, y: 240))
  #expect(live.noteFrames == final.noteFrames)
  #expect(live.connectionPoints(edges[0]) == final.connectionPoints(edges[0]))
  #expect(live.connectionPoints(edges[1])?.last == base.connectionPoints(edges[1])?.last)
  #expect(live.connectionPoints(edges[1])?.first != base.connectionPoints(edges[1])?.first)
  #expect(result.diagrams[0].route(edges[0]).points.first?.x == 270)
  #expect(result.diagrams[0].route(edges[0]).points.first?.y == 160)
}

@Test func groupMovementRespectsDiagramAxes() throws {
  for (type, kind) in [(Diagram.Kind.useCase, "useCase"), (.sequence, "participant")] {
    let empty = try Project.empty().addingDiagram("Demo", kind: type)
    let id = empty.diagrams[0].id
    let project = try empty.adding("First", kind: kind, in: id)
      .adding("Second", kind: kind, in: id)
      .adding("Other", kind: kind, in: id)
    let diagram = project.diagrams[0]
    let ids = project.elements(in: diagram).map(\.id)
    let base = try OverThinkCore.Preview(project: project, diagram: diagram)
    let move = CanvasMove([ids[0], ids[1]], by: CGSize(width: -55, height: 75), from: base)
    let live = try move.preview(in: diagram, project: project)
    let saved = try move.apply(to: project, in: id)
    let final = try OverThinkCore.Preview(project: saved, diagram: saved.diagrams[0])
    #expect(live.frames == final.frames)
    for key in ids.prefix(2) {
      let expected = base.frames[key]?.offsetBy(dx: -55, dy: type == .sequence ? 0 : 75)
      #expect(final.frames[key] == expected)
    }
    #expect(final.frames[ids[2]] == base.frames[ids[2]])
  }
}

@MainActor @Test func classMarkerClickPreviewCancelAndUndo() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Demo", kind: .class)
  let diagram = empty.diagrams[0].id
  let project = try empty.adding("A", kind: "class", in: diagram, at: .zero)
    .adding("B", kind: "class", in: diagram, at: CGPoint(x: 500, y: 120))
  editor.reset(project, file: nil)
  let source = editor.elements[0].id
  let target = editor.elements[1].id
  let frame = try #require(editor.preview?.frames[source])
  let board = Board(frame: CGRect(x: 0, y: 0, width: 1600, height: 800))
  let undo = UndoManager()
  editor.undoManager = undo
  undo.groupsByEvent = false
  func event(_ p: CGPoint, _ type: NSEvent.EventType) throws -> NSEvent {
    let event = NSEvent.mouseEvent(
      with: type, location: board.convert(CGPoint(x: p.x * 2, y: p.y * 2), to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1,
      clickCount: 1,
      pressure: 1)
    guard let event else { throw ProjectError("Could not create mouse event") }
    return event
  }
  func click(_ p: CGPoint) throws {
    board.state = CanvasView(
      editor: editor, preview: editor.preview, selection: editor.selectedObjects,
      selectedConnection: editor.selectedConnection, zoom: 2, offset: .zero)
    board.mouseDown(with: try event(p, .leftMouseDown))
    board.mouseUp(with: try event(p, .leftMouseUp))
  }
  let destination = CGPoint(x: 510, y: 140)
  for side in Side.allCases {
    editor.selection = source
    try click(OverThinkCore.Anchor(side).point(in: frame))
    #expect(editor.markerAnchor?.side == side)
    board.mouseMoved(with: try event(destination, .mouseMoved))
    #expect(board.connectionTarget(at: destination, state: try #require(board.state)) == target)
    if side == .top {
      let escape = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [],
          timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1B}",
          charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
      board.keyDown(with: escape)
    } else {
      try click(side == .left ? CGPoint(x: 20, y: 20) : CGPoint(x: 360, y: 240))
    }
    #expect(editor.connectionTool == nil)
    #expect(!editor.dirty && !undo.canUndo)
  }
  editor.selection = source
  try click(CGPoint(x: frame.maxX, y: frame.midY))
  undo.beginUndoGrouping()
  try click(destination)
  undo.endUndoGrouping()
  let edge = try #require(editor.project?.document.model.relations.first)
  #expect(edge.kind == .directedAssociation)
  #expect(editor.selectedConnection == edge.id)
  #expect(editor.diagram?.route(edge.id).source?.side == .right)
  undo.undo()
  #expect(editor.diagram?.relations.isEmpty == true)
}

@Test func newConnectionDefaultsAreLocalToNewRoute() throws {
  let name = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: name))
  defer { defaults.removePersistentDomain(forName: name) }
  #expect(NewRoute(defaults: defaults).routing == .straight)
  defaults.set("auto", forKey: "newRouting")
  defaults.set(7.0, forKey: "newRadius")
  var original = Route.empty(UUID())
  NewRoute(defaults: defaults).configure(&original, anchor: nil)
  defaults.set("rounded", forKey: "newRouting")
  defaults.set(13.0, forKey: "newRadius")
  var next = Route.empty(UUID())
  NewRoute(defaults: defaults).configure(&next, anchor: OverThinkCore.Anchor(.bottom))
  #expect(next.routing == .rounded)
  #expect(next.source?.side == .bottom)
  #expect(next.overrides?.arrow?.radius == 13)
  #expect(original.routing == nil)
  #expect(original.overrides == nil)
}

@MainActor @Test func classToolPinsAndEndpointDrag() throws {
  let editor = Editor()
  defer { editor.discardProject() }
  let empty = try Project.empty().addingDiagram("Demo", kind: .class)
  let diagram = empty.diagrams[0].id
  let project = try empty.adding("Client", kind: "class", in: diagram, at: CGPoint(x: 40, y: 60))
    .adding("Server", kind: "class", in: diagram, at: CGPoint(x: 440, y: 140))
  editor.reset(project, file: nil)
  let source = editor.elements[0].id
  let target = editor.elements[1].id
  let a = try #require(editor.preview?.frames[source])
  let b = try #require(editor.preview?.frames[target])
  let board = Board(frame: CGRect(x: 0, y: 0, width: 1400, height: 800))
  let undo = UndoManager()
  editor.undoManager = undo
  undo.groupsByEvent = false
  let zoom = 1.5
  func send(_ type: NSEvent.EventType, _ p: CGPoint) throws {
    board.state = CanvasView(
      editor: editor, preview: editor.preview, selection: editor.selectedObjects,
      selectedConnection: editor.selectedConnection, zoom: zoom, offset: .zero)
    let point = board.convert(CGPoint(x: p.x * zoom, y: p.y * zoom), to: nil)
    guard
      let event = NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 1, clickCount: 1, pressure: 1)
    else { throw ProjectError("Could not create mouse event") }
    switch type {
    case .mouseMoved: board.mouseMoved(with: event)
    case .leftMouseDown: board.mouseDown(with: event)
    case .leftMouseDragged: board.mouseDragged(with: event)
    case .leftMouseUp: board.mouseUp(with: event)
    default: break
    }
  }
  func click(_ p: CGPoint) throws {
    try send(.leftMouseDown, p)
    try send(.leftMouseUp, p)
  }
  let start = CGPoint(x: a.maxX + 3, y: a.midY)
  let finish = CGPoint(x: b.midX, y: b.maxY + 3)
  for kind in editor.connectionKinds {
    editor.connectionTool = kind
    try send(.mouseMoved, start)
    #expect(board.connectionTarget(at: start, state: try #require(board.state)) == source)
    try click(start)
    #expect(editor.markerAnchor?.side == .right)
    try send(.mouseMoved, finish)
    #expect(board.connectionTarget(at: finish, state: try #require(board.state)) == target)
    #expect(!editor.dirty)
    undo.beginUndoGrouping()
    try click(finish)
    undo.endUndoGrouping()
    let edge = try #require(editor.project?.document.model.relations.first)
    #expect(edge.kind.rawValue == kind)
    #expect(editor.diagram?.route(edge.id).source?.side == .right)
    #expect(editor.diagram?.route(edge.id).target?.side == .bottom)
    #expect(editor.selectedConnection == edge.id)
    #expect(editor.connectionTool == nil)

    try click(CGPoint(x: a.midX, y: a.midY))
    let pin = OverThinkCore.Anchor(.top).point(in: a)
    try send(.leftMouseDown, start)
    try send(.leftMouseDragged, pin)
    #expect(board.dragPreview?.handles(edge.id)?.first == pin)
    #expect(editor.diagram?.route(edge.id).source?.side == .right)
    undo.beginUndoGrouping()
    try send(.leftMouseUp, pin)
    undo.endUndoGrouping()
    #expect(editor.diagram?.relations == [edge.id])
    #expect(editor.diagram?.route(edge.id).source?.side == .top)
    #expect(editor.diagram?.route(edge.id).target?.side == .bottom)
    undo.undo()
    #expect(editor.diagram?.route(edge.id).source?.side == .right)
    undo.undo()
    #expect(!editor.dirty)
  }

  let connected = try project.connecting(source, target, kind: "dependency", label: "", in: diagram)
  let id = try #require(connected.diagrams[0].relations.first)
  let manual = try connected.changingRoute(id, in: diagram) {
    $0.routing = .polyline
    $0.points = [.init(x: 350, y: 310)]
    $0.source = OverThinkCore.Anchor(.right)
    $0.target = OverThinkCore.Anchor(.bottom)
  }
  editor.reset(manual, file: nil)
  editor.selection = target
  let left = OverThinkCore.Anchor(.left).point(in: b)
  try send(.leftMouseDown, finish)
  try send(.leftMouseDragged, left)
  #expect(board.dragPreview?.handles(id)?.last == left)
  try send(.leftMouseUp, .zero)
  #expect(!editor.dirty && board.dragPreview == nil)
  #expect(editor.diagram?.route(id).target?.side == .bottom)

  try send(.leftMouseDown, finish)
  try send(.leftMouseDragged, left)
  undo.beginUndoGrouping()
  try send(.leftMouseUp, left)
  undo.endUndoGrouping()
  let route = try #require(editor.diagram?.route(id))
  #expect(route.target?.side == .left)
  #expect(route.source?.side == .right)
  #expect(route.routing == .polyline)
  #expect(route.points.map { CGPoint(x: $0.x, y: $0.y) } == [CGPoint(x: 350, y: 310)])
}

@MainActor @Test func doubleClickRespectsViewportAndCreationPreference() throws {
  let editor = Editor()
  let defaults = UserDefaults.standard
  let key = "doubleClickCreation"
  let old = defaults.object(forKey: key)
  defer {
    defaults.set(old, forKey: key)
    editor.discardProject()
  }
  let project = try Project.empty().addingDiagram("Demo", kind: .class)
  let sheet = project.diagrams[0].id
  editor.reset(try project.adding("Order", kind: "class", in: sheet, at: .zero), file: nil)
  let board = Board(frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
  board.state = CanvasView(
    editor: editor, preview: editor.preview, selection: [],
    selectedConnection: nil, zoom: 2, offset: CGSize(width: 50, height: 60))
  func doubleClick(_ x: CGFloat, _ y: CGFloat) throws {
    let point = board.convert(CGPoint(x: x * 2 + 50, y: y * 2 + 60), to: nil)
    let event = try #require(
      NSEvent.mouseEvent(
        with: .leftMouseDown, location: point,
        modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 2, clickCount: 2, pressure: 1))
    board.mouseDown(with: event)
  }
  defaults.set(false, forKey: key)
  try doubleClick(420, 230)
  #expect(editor.creation == nil)
  defaults.set(true, forKey: key)
  try doubleClick(50, 20)
  #expect(editor.renaming == editor.elements.first?.id)
  #expect(editor.creation == nil)
  editor.renaming = nil
  try doubleClick(420, 230)
  #expect(editor.creation?.point == CGPoint(x: 420, y: 230))
  #expect(editor.creation?.kind == "class")
  #expect(!editor.dirty)
}

@MainActor @Test func gridThinsAtSmallScales() {
  #expect(CanvasGrid.spacing(zoom: 1) == 18)
  #expect(CanvasGrid.spacing(zoom: 2) == 36)
  #expect(CanvasGrid.spacing(zoom: 0.5) == 18)
  #expect(CanvasGrid.spacing(zoom: 0.1) >= 12)
}
