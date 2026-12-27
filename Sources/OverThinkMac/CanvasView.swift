import OverThinkCore
import SwiftUI

struct CanvasView: NSViewRepresentable {
  let editor: Editor
  let preview: OverThinkCore.Preview?
  let selection: Set<UUID>
  let selectedConnection: UUID?
  let zoom: Double
  let offset: CGSize
  func makeNSView(context: Context) -> Board { Board() }
  func updateNSView(_ board: Board, context: Context) {
    if board.state?.offset != offset || board.state?.zoom != zoom || editor.quickLink == nil {
      board.cancelHover()
    }
    board.state = self
    if let kind = editor.placement {
      board.toolSample = Creation(kind: kind, point: nil, size: nil).sample(editor)
    } else {
      board.toolSample = nil
    }
    board.needsDisplay = true
  }
}

final class Board: NSView {
  var state: CanvasView?
  var arrowDrag: ArrowDrag?
  var movingEndpoint: ClassEndpoint?
  var sizing: Container?
  var drawingKind: String?
  var toolSample: OverThinkCore.Preview.Placement?
  var hoverPoint: CGPoint?
  var activationResize: ActivationResize?
  var markerPress: CGPoint?
  var markerDragged = false
  var hoverTask: Task<Void, Never>?
  var hoverTarget: UUID?
  var hoverProgress: CGFloat = 0
  var connectionDefaults = UserDefaults.standard
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
        owner: self))
  }
  override func mouseExited(with event: NSEvent) {
    cancelHover()
    hoverPoint = nil
    needsDisplay = true
  }
  override func mouseMoved(with event: NSEvent) {
    let previous = hoverPoint
    hoverPoint = point(event)
    guard let state else { return }
    scheduleHover(state)
    if state.editor.placement != nil || state.editor.connectionTool != nil
      || state.editor.diagram?.type == .sequence
    {
      needsDisplay = true
    } else if let frame = markerFrame(state) {
      let old = previous.flatMap { marker(at: $0, frame: frame, zoom: state.zoom) }
      let new = hoverPoint.flatMap { marker(at: $0, frame: frame, zoom: state.zoom) }
      if old != new { needsDisplay = true }
    }
  }
  var start: CGPoint?
  var marqueeBase: Set<UUID>?
  var marqueeIDs: Set<UUID>?
  var panning = false
  var movement: CanvasMove? {
    didSet {
      dragPreview = nil
      if (oldValue == nil) != (movement == nil) { state?.editor.movingCards = movement != nil }
    }
  }
  var dragRevision: UUID?
  var dragDiagram: UUID?
  var ghost: CGRect?
  var dragPreview: OverThinkCore.Preview?
  var draggedID: UUID?
  var link = false
  var space = false
  var guideX: CGFloat?
  var guideY: CGFloat?
  var linkEnd: CGPoint?
  var moving: UUID?
  var dropY: CGFloat?
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    guard let state, let c = NSGraphicsContext.current?.cgContext else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: state.offset.width, y: state.offset.height)
    c.scaleBy(x: state.zoom, y: state.zoom)
    // Mouse events can arrive faster than the display refreshes.
    if dragPreview == nil, let move = movement, dragRevision == state.editor.revision,
      dragDiagram == state.editor.current, let project = state.editor.project,
      let diagram = state.editor.diagram
    {
      dragPreview = try? move.preview(in: diagram, project: project)
    }
    let preview = dragPreview ?? state.preview
    if let id = state.selectedConnection, let points = preview?.connectionPoints(id) {
      c.saveGState()
      c.setStrokeColor(NSColor(Brand.violet).withAlphaComponent(0.35).cgColor)
      c.setLineWidth(8 / state.zoom)
      c.setLineJoin(.round)
      c.setLineCap(.round)
      c.addLines(between: points)
      c.strokePath()
      c.restoreGState()
    }
    preview?.drawScene(c)
    if let preview {
      drawActivations(c, preview: preview, state: state)
      drawHandles(c, preview: preview, state: state)
    }
    c.setStrokeColor(NSColor(Brand.violet).cgColor)
    c.setLineWidth(1 / state.zoom)
    if let toolSample, let hoverPoint, drawingKind == nil {
      c.saveGState()
      c.translateBy(x: hoverPoint.x, y: toolSample.isParticipant ? 0 : hoverPoint.y)
      c.setAlpha(0.55)
      toolSample.draw(in: c)
      c.restoreGState()
    }
    if let ghost, sizing != nil || drawingKind != nil { c.stroke(ghost) }
    if let preview, let project = state.editor.project, let diagram = state.editor.diagram {
      let creation = state.editor.creation
      let area = drawingKind != nil ? ghost : creation?.captureArea
      if let area, area.width >= 100, area.height >= 60 {
        c.setFillColor(NSColor(Brand.violet).withAlphaComponent(0.18).cgColor)
        for id in project.captureCandidates(in: area, diagram: diagram, preview: preview) {
          if let frame = preview.frames[id] {
            c.fill(frame)
            c.stroke(frame.insetBy(dx: -3, dy: -3), width: 2 / state.zoom)
          }
        }
      }
    }
    if let id = state.selection.first, let bounds = preview?.containerFrames[id] {
      if state.editor.diagram?.type == .class,
        let box = state.editor.diagram?.containers?.first(where: { $0.id == id })
      {
        c.addLines(between: box.packageTab(in: bounds))
        c.closePath()
        c.strokePath()
      } else {
        c.stroke(bounds)
      }
      c.setFillColor(NSColor(Brand.violet).cgColor)
      c.fill(CGRect(x: bounds.maxX - 5, y: bounds.maxY - 5, width: 10, height: 10))
    }
    if state.editor.quickLink == nil, let kind = state.editor.connectionTool,
      state.editor.diagram?.type == .useCase || state.editor.diagram?.type == .activity, let preview
    {
      for (id, rect) in preview.frames
      where !state.editor.accepts(id, kind: kind) && id != state.editor.connectionSource {
        c.setFillColor(NSColor.textBackgroundColor.withAlphaComponent(0.65).cgColor)
        c.fill(rect)
      }
    }
    if let guideX {
      c.strokeLineSegments(between: [CGPoint(x: guideX, y: -100000), CGPoint(x: guideX, y: 100000)])
    }
    if let guideY {
      c.strokeLineSegments(between: [CGPoint(x: -100000, y: guideY), CGPoint(x: 100000, y: guideY)])
    }
    if let start, let linkEnd { c.strokeLineSegments(between: [start, linkEnd]) }
    if let dropY, let rect = state.preview?.bounds {
      c.strokeLineSegments(between: [
        CGPoint(x: rect.minX, y: dropY), CGPoint(x: rect.maxX, y: dropY),
      ])
    }
    if marqueeBase != nil, let ghost {
      c.setFillColor(NSColor(Brand.violet).withAlphaComponent(0.10).cgColor)
      c.fill(ghost)
      c.stroke(ghost)
    }
    for id in marqueeIDs ?? state.selection where id != state.editor.noteEdit?.id {
      guard let frame = preview?.frames[id] ?? preview?.noteFrames[id] else { continue }
      c.setStrokeColor(NSColor(Brand.violet).cgColor)
      if preview?.frames[id] != nil {
        highlightNode(id, frame: frame, in: c, state: state)
      } else {
        c.stroke(frame.insetBy(dx: -4, dy: -4), width: 2 / state.zoom)
      }
    }
    drawMarkers(c, state: state)
    drawPackageDrop(c, state: state)
  }
  override func flagsChanged(with event: NSEvent) {
    super.flagsChanged(with: event)
    guard var move = movement, let state, state.editor.diagram?.type == .class else { return }
    move.keepPackage = state.editor.keepPackage || event.modifierFlags.contains(.option)
    movement = move
    needsDisplay = true
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = convert(e.locationInWindow, from: nil)
    guard let state else { return p }
    return CGPoint(
      x: (p.x - state.offset.width) / state.zoom, y: (p.y - state.offset.height) / state.zoom)
  }
  override func keyDown(with e: NSEvent) {
    guard let state else { return }
    let editor = state.editor
    if editor.showExportOptions {
      if e.keyCode == 53 { editor.showExportOptions = false } else { super.keyDown(with: e) }
      return
    }
    switch e.keyCode {
    case 51, 117:
      guard !e.isARepeat, editor.renaming == nil,
        e.modifierFlags.intersection([.command, .control, .option]).isEmpty
      else { return }
      if let id = editor.selectedConnection {
        editor.removeConnection(id)
      } else if let id = editor.selection {
        editor.removeFromDiagram(id)
      }
    case 53:
      resetGesture()
      editor.selection = nil
      editor.creation = nil
      editor.selectedConnection = nil
      editor.connectionTool = nil
    case 49: space = true
    case 48 where !editor.elements.isEmpty:
      editor.cycleElement(e.modifierFlags.contains(.shift) ? -1 : 1)
    case 36:
      if let id = editor.selection, !editor.readOnly { editor.properties = .element(id) }
    case 123...126:
      let ids = editor.selectedObjects
      guard !ids.isEmpty, let current = editor.current, let preview = editor.preview,
        ids.allSatisfy({ preview.frames[$0] != nil || preview.noteFrames[$0] != nil })
      else { return }
      let amount: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
      let dx: CGFloat = e.keyCode == 123 ? -amount : e.keyCode == 124 ? amount : 0
      let dy: CGFloat = e.keyCode == 126 ? -amount : e.keyCode == 125 ? amount : 0
      var move = CanvasMove(ids, by: CGSize(width: dx, height: dy), from: preview)
      move.keepPackage = editor.keepPackage || e.modifierFlags.contains(.option)
      editor.edit { try move.apply(to: $0, in: current) }
    default: super.keyDown(with: e)
    }
  }
  override func keyUp(with e: NSEvent) {
    if e.keyCode == 49 { space = false } else { super.keyUp(with: e) }
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    guard let state else { return }
    let p = point(e)
    let hit = state.preview?.frames.first { $0.value.contains(p) }
    let editor = state.editor
    if space {
      panning = true
      return
    }
    cancelHover()
    if markerClick(p, state: state) { return }
    if !editor.readOnly, let kind = editor.placement, editor.current != nil {
      editor.placement = nil
      if ["system", "package", "swimlane"].contains(kind) {
        drawingKind = kind
        start = p
      } else {
        editor.begin(kind, at: p)
      }
      return
    }
    if !editor.readOnly, let kind = editor.connectionTool {
      guard let diagram = editor.diagram, note(at: p) == nil,
        let id = diagram.type != .sequence ? hit?.key : participant(at: p)
      else { return }
      guard editor.accepts(id, kind: kind) else {
        NSSound.beep()
        return
      }
      if let source = editor.connectionSource {
        guard kind != "self" || source == id else {
          NSSound.beep()
          return
        }
        editor.selection = source
        editor.connectionTool = nil
        if diagram.type != .sequence {
          if let project = editor.project {
            editor.attempt {
              try editor.connect(project, from: source, to: id, kind: kind, diagram: diagram.id)
            }
          }
        } else {
          editor.linkTarget = id
          editor.pendingKind = kind
          editor.action = "Connect"
        }
      } else {
        editor.connectionSource = id
        editor.selection = id
      }
      return
    }
    let noteID = note(at: p)
    if let id = noteID ?? hit?.key, e.clickCount == 1 {
      if e.modifierFlags.contains(.shift) {
        var ids = editor.selectedObjects.filter { state.preview?.containerFrames[$0] == nil }
        ids.formSymmetricDifference([id])
        editor.selectObjects(ids)
        return
      }
      if editor.group.contains(id) {
        if editor.readOnly {
          editor.selectObjects([id])
        } else {
          beginMove(id, at: p, editor: editor)
        }
        return
      }
    }
    if let noteID {
      editor.selectObjects([noteID])
      guard !editor.readOnly else { return }
      if e.clickCount == 2 {
        editor.startNote(noteID)
      } else {
        beginMove(noteID, at: p, editor: editor)
      }
      return
    }
    if !editor.readOnly, let id = state.selectedConnection,
      let h = state.preview?.arrowHandle(id, at: p, tolerance: 8 / state.zoom, zoom: state.zoom)
    {
      arrowDown(id, at: p, double: e.clickCount == 2, state: state, handle: h)
      return
    }
    let additive = e.modifierFlags.contains(.shift)
    let previous: Set<UUID> =
      additive ? editor.selectedObjects.filter { state.preview?.containerFrames[$0] == nil } : []
    if let hit { editor.selection = hit.key }
    if hit == nil, let id = state.preview?.relations(at: p, tolerance: 5 / state.zoom).first {
      editor.selection = nil
      editor.selectedConnection = id
      guard !editor.readOnly else { return }
      arrowDown(id, at: p, double: e.clickCount == 2, state: state)
      return
    }
    if hit == nil,
      var box = editor.diagram?.containers?.last(where: { item in
        guard let r = state.preview?.containerFrames[item.id] else { return false }
        return r.insetBy(dx: -6, dy: -6).contains(p)
          && (p.y < item.y + 32 || !r.insetBy(dx: 10, dy: 10).contains(p))
      })
    {
      if box.collapsed != true, let rect = state.preview?.containerFrames[box.id] {
        box.width = rect.width
        box.height = rect.height
      }
      editor.selection = box.id
      guard !editor.readOnly else { return }
      if e.clickCount == 2 {
        editor.inlineName = box.name
        editor.renaming = box.id
        return
      }
      start = p
      sizing = box
      return
    }
    guard editor.current != nil else { return }
    if hit == nil, e.clickCount == 1,
      state.preview?.messageFrames.values.contains(where: { $0.contains(p) }) != true
    {
      start = p
      if !additive { editor.selection = nil }
      marqueeBase = previous
      return
    }
    guard !editor.readOnly else { return }
    if hit == nil { editor.selection = nil }
    if let message = state.preview?.messageFrames.first(where: { $0.value.contains(p) }) {
      editor.selectedConnection = message.key
      if e.clickCount == 2 {
        if !editor.startNote(message.key) { editor.properties = .event(message.key) }
      } else {
        moving = message.key
      }
      return
    }
    guard let hit else {
      if e.clickCount == 2, editor.creation == nil, editor.sectionEdit == nil,
        UserDefaults.standard.object(forKey: "doubleClickCreation") as? Bool ?? true
      {
        editor.begin(editor.defaultElement, at: p)
      }
      return
    }
    if e.clickCount == 2 {
      if let section = compartment(hit.key, at: p) {
        if section.kind == .literal {
          if let row = section.member(at: p) { editor.properties = .member(row) }
        } else {
          editor.startSection(hit.key, kind: section.kind, at: p)
        }
        return
      }
      editor.inlineName = editor.selectedName
      editor.renaming = hit.key
    } else {
      link =
        editor.project?.subjects[hit.key]?.activity != .final
        && !hit.value.insetBy(dx: 8, dy: 8).contains(p)
      beginMove(hit.key, at: p, editor: editor)
    }
  }
  func beginMove(_ id: UUID, at point: CGPoint, editor: Editor) {
    draggedID = id
    start = point
    dragRevision = editor.revision
    dragDiagram = editor.current
  }

  override func mouseDragged(with e: NSEvent) {
    guard let state else { return }
    if panning {
      state.editor.offset.width += e.deltaX
      state.editor.offset.height += e.deltaY
      return
    }
    if let activationResize {
      resizeActivation(activationResize, to: point(e), state: state, commit: false)
      return
    }
    if markerPress != nil {
      updateMarkerDrag(point(e), state: state)
      return
    }
    if let movingEndpoint {
      moveEndpoint(movingEndpoint, to: point(e), state: state, commit: false)
      return
    }
    if let arrowDrag {
      arrowMoved(arrowDrag, event: e, state: state)
      return
    }
    if let start, drawingKind != nil || sizing != nil || marqueeBase != nil {
      let p = point(e)
      if let box = sizing {
        var rect = box.rect
        if start.x > rect.maxX - 14 && start.y > rect.maxY - 14 {
          rect.size = CGSize(width: max(100, p.x - box.x), height: max(60, p.y - box.y))
        } else {
          rect = rect.offsetBy(dx: p.x - start.x, dy: p.y - start.y)
        }
        ghost = rect
      } else {
        ghost = CGRect(
          x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x),
          height: abs(p.y - start.y))
        if let marqueeBase, let ghost, let preview = state.preview {
          var ids = marqueeBase
          for (id, frame) in preview.frames where ghost.intersects(frame) { ids.insert(id) }
          for (id, frame) in preview.noteFrames where ghost.intersects(frame) { ids.insert(id) }
          marqueeIDs = ids
        }
      }
      needsDisplay = true
      return
    }
    if moving != nil {
      dropY = point(e).y
      needsDisplay = true
      return
    }
    if let start, let id = draggedID, let preview = state.preview,
      let frame = preview.frames[id] ?? preview.noteFrames[id],
      dragRevision == state.editor.revision, dragDiagram == state.editor.current
    {
      let original = frame.origin
      let ids = state.editor.selectedObjects
      guard ids.contains(id) else { return }
      if link && state.editor.diagram?.type != .sequence {
        let p = point(e)
        guard hypot(p.x - start.x, p.y - start.y) * state.zoom > 5 else { return }
        link = false
        beginQuickLink(
          id, at: start,
          side: OverThinkCore.Anchor.nearest(start, in: connectionFrame(id, state: state) ?? frame)
            .side, state: state)
        updateMarkerDrag(p, state: state)
        return
      }
      if link {
        linkEnd = point(e)
        needsDisplay = true
        return
      }
      let p = point(e)
      ghost = CGRect(
        x: original.x + p.x - start.x, y: original.y + p.y - start.y, width: frame.width,
        height: frame.height)
      guideX = nil
      guideY = nil
      for (key, target) in preview.frames where !ids.contains(key) {
        guard let rect = ghost else { continue }
        if abs(target.minX - rect.minX) < 5 / state.zoom {
          guideX = target.minX
          ghost?.origin.x = target.minX
        }
        if abs(target.minY - rect.minY) < 5 / state.zoom {
          guideY = target.minY
          ghost?.origin.y = target.minY
        }
      }
      if let ghost {
        let delta = CGSize(width: ghost.minX - original.x, height: ghost.minY - original.y)
        var move = CanvasMove(ids, by: delta, from: preview)
        move.keepPackage = state.editor.keepPackage || e.modifierFlags.contains(.option)
        movement = move
      }
      needsDisplay = true
    }
  }
  func resetGesture() {
    cancelHover()
    activationResize = nil
    markerPress = nil
    markerDragged = false
    panning = false
    marqueeBase = nil
    marqueeIDs = nil
    movement = nil
    arrowDrag = nil
    movingEndpoint = nil
    sizing = nil
    drawingKind = nil
    start = nil
    ghost = nil
    dragPreview = nil
    draggedID = nil
    link = false
    linkEnd = nil
    moving = nil
    dropY = nil
    guideX = nil
    guideY = nil
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    defer { resetGesture() }
    guard let state, let diagram = state.editor.current else { return }
    if let activationResize {
      resizeActivation(activationResize, to: point(e), state: state, commit: true)
      return
    }
    if markerPress != nil {
      updateMarkerDrag(point(e), state: state)
      if markerDragged { finishQuickLink(at: point(e), state: state) }
      return
    }
    if let marqueeIDs {
      state.editor.selectObjects(marqueeIDs)
      return
    }
    if let movingEndpoint {
      moveEndpoint(movingEndpoint, to: point(e), state: state, commit: true)
      return
    }
    if let drag = arrowDrag, let p = drag.point, let preview = state.preview,
      let view = state.editor.diagram
    {
      state.editor.edit {
        try $0.editArrow(
          drag.id, in: view, preview: preview, handle: drag.handle, start: drag.start, point: p)
      }
      return
    }
    if let drawingKind, let start {
      let rect = ghost.flatMap { $0.width >= 100 && $0.height >= 60 ? $0 : nil }
      state.editor.begin(drawingKind, at: rect?.origin ?? start, size: rect?.size)
      return
    }
    if var box = sizing, let ghost {
      box.x = ghost.minX
      box.y = ghost.minY
      box.width = ghost.width
      box.height = ghost.height
      state.editor.edit { try $0.framing(box, in: diagram) }
      return
    }
    if let moving, let dropY, let messages = state.preview?.messageFrames {
      guard
        let target = messages.min(by: { abs($0.value.midY - dropY) < abs($1.value.midY - dropY) }),
        target.key != moving
      else { return }
      state.editor.edit {
        try $0.movingEvent(
          moving, in: diagram,
          to: dropY < target.value.midY ? .before(target.key) : .after(target.key))
      }
      return
    }
    guard let id = draggedID, dragRevision == state.editor.revision, dragDiagram == diagram else {
      return
    }
    if link, state.editor.diagram?.type == .sequence,
      let target = state.preview?.frames.first(where: { $0.value.contains(point(e)) }),
      target.key != id
    {
      state.editor.linkTarget = target.key
      state.editor.action = "Connect"
    } else if var movement {
      movement.keepPackage = state.editor.keepPackage || e.modifierFlags.contains(.option)
      guard movement.delta != .zero, movement.ids == state.editor.selectedObjects else { return }
      state.editor.edit { try movement.apply(to: $0, in: diagram) }
    } else if !state.editor.group.isEmpty {
      state.editor.selectObjects([id])
    }
  }
  override func magnify(with e: NSEvent) {
    cancelHover()
    guard let state else { return }
    let p = point(e)
    let zoom = min(5, max(0.1, state.zoom * (1 + e.magnification)))
    state.editor.offset.width += p.x * (state.zoom - zoom)
    state.editor.offset.height += p.y * (state.zoom - zoom)
    state.editor.zoom = zoom
  }
  override func scrollWheel(with e: NSEvent) {
    cancelHover()
    state?.editor.offset.width += e.scrollingDeltaX
    state?.editor.offset.height += e.scrollingDeltaY
  }
}
