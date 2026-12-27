import AppKit
import OverThinkCore

struct QuickLink {
  let source: UUID
  let revision: UUID
  let diagram: UUID
  let messageY: CGFloat?
  var activation: Activation?
  var forceCall = false
  func answers(_ target: UUID) -> Bool {
    !forceCall && activation?.caller == target && activation?.adjustable == true
  }
}

extension Board {
  func lifeline(at point: CGPoint, state: CanvasView) -> UUID? {
    guard let preview = state.preview, note(at: point) == nil else { return nil }
    if let bar = preview.activation(at: point, tolerance: 3 / state.zoom) { return bar.participant }
    return preview.frames.first { id, frame in
      point.y > frame.maxY && point.y <= (preview.lifelineEnds[id] ?? frame.maxY)
        && abs(point.x - frame.midX) <= 10 / state.zoom
    }?.key
  }

  func beginQuickLink(_ source: UUID, at p: CGPoint, side: Side?, state: CanvasView) {
    let editor = state.editor
    guard let diagram = editor.diagram else { return }
    let bar = state.preview?.activation(at: p, tolerance: 3 / state.zoom)
    editor.selection = bar == nil ? source : nil
    switch diagram.type {
    case .class: editor.connectionTool = "directedAssociation"
    case .activity: editor.connectionTool = "controlFlow"
    case .useCase: editor.connectionTool = "association"
    case .sequence: editor.connectionTool = "synchronous"
    }
    editor.connectionSource = source
    editor.markerAnchor = side.map { OverThinkCore.Anchor($0) }
    editor.quickLink = QuickLink(
      source: source, revision: editor.revision, diagram: diagram.id,
      messageY: diagram.type == .sequence ? p.y : nil, activation: bar)
    markerPress = p
    hoverPoint = p
    needsDisplay = true
  }

  func updateMarkerDrag(_ p: CGPoint, state: CanvasView) {
    guard let start = markerPress else { return }
    if hypot(p.x - start.x, p.y - start.y) * state.zoom > 5 { markerDragged = true }
    hoverPoint = p
    needsDisplay = true
  }

  func quickKind(to id: UUID, state: CanvasView) -> String? {
    let editor = state.editor
    guard let link = editor.quickLink, link.source != id, link.revision == editor.revision,
      link.diagram == editor.current, !editor.readOnly, editor.project != nil,
      let diagram = editor.diagram
    else { return nil }
    switch diagram.type {
    case .class, .activity, .useCase:
      return editor.targetKind(from: link.source, to: id)
    case .sequence:
      guard let y = link.messageY, let preview = state.preview, let frame = preview.frames[id],
        y > frame.maxY, y <= (preview.lifelineEnds[id] ?? frame.maxY)
      else { return nil }
      return link.answers(id) ? "reply" : "synchronous"
    }
  }

  func targetPin(_ target: UUID, at p: CGPoint, state: CanvasView) -> OverThinkCore.Anchor? {
    let editor = state.editor
    guard let frame = connectionFrame(target, state: state), editor.diagram?.type != .sequence
    else { return nil }
    if let side = marker(at: p, frame: frame, zoom: state.zoom) {
      return OverThinkCore.Anchor(side)
    }
    guard let link = editor.quickLink, let start = connectionFrame(link.source, state: state),
      let origin = editor.markerAnchor?.point(in: start)
    else { return nil }
    return OverThinkCore.Anchor(OverThinkCore.Anchor.nearest(origin, in: frame).side)
  }

  func finishQuickLink(at p: CGPoint, state: CanvasView) {
    let editor = state.editor
    guard let link = editor.quickLink else { return }
    cancelHover()
    needsDisplay = true
    guard let target = connectionTarget(at: p, state: state),
      let kind = quickKind(to: target, state: state), let project = editor.project
    else {
      editor.connectionTool = nil
      return
    }
    let sourcePin = editor.markerAnchor
    let endPin = targetPin(target, at: p, state: state)
    editor.connectionTool = nil
    editor.attempt {
      if let y = link.messageY {
        try editor.quickMessage(project, link: link, to: target, at: y)
      } else {
        try editor.connect(
          project, from: link.source, to: target, kind: kind, diagram: link.diagram,
          anchor: sourcePin, targetAnchor: endPin)
      }
    }
  }

  func cancelHover() {
    hoverTask?.cancel()
    hoverTask = nil
    hoverTarget = nil
    hoverProgress = 0
  }

  func scheduleHover(_ state: CanvasView) {
    guard let link = state.editor.quickLink, markerPress == nil,
      connectionDefaults.bool(forKey: "connectOnHover"), let p = hoverPoint,
      let id = connectionTarget(at: p, state: state)
    else {
      cancelHover()
      return
    }
    guard hoverTarget != id else { return }
    cancelHover()
    hoverTarget = id
    hoverTask = Task { [weak self] in
      let start = ContinuousClock.now
      for step in 1...11 {
        do {
          try await Task.sleep(
            until: start.advanced(by: .milliseconds(50 * step)), clock: .continuous)
        } catch { return }
        self?.hoverProgress = CGFloat(step) / 11
        self?.needsDisplay = true
      }
      guard let self, self.hoverTarget == id else { return }
      self.cancelHover()
      guard let current = self.state, current.editor.quickLink?.source == link.source,
        current.editor.revision == link.revision, current.editor.current == link.diagram,
        self.window?.isKeyWindow != false, self.connectionDefaults.bool(forKey: "connectOnHover"),
        let point = self.hoverPoint, self.connectionTarget(at: point, state: current) == id
      else { return }
      self.finishQuickLink(at: point, state: current)
    }
  }
}

extension Editor {
  func quickMessage(_ project: Project, link: QuickLink, to target: UUID, at y: CGFloat) throws {
    guard !readOnly, let preview, link.revision == revision, link.diagram == current else { return }
    let id: UUID
    if let bar = link.activation, link.answers(target) {
      let (updated, reply) = try project.answering(bar, in: link.diagram)
      if bar.reply == nil { try apply(updated) }
      id = reply
    } else {
      let destination = link.activation?.insertion ?? preview.messageDestination(at: y)
      let (updated, call) = try project.sequenceCall(
        from: link.source, to: target, in: link.diagram, at: destination)
      try apply(updated)
      id = call
    }
    editMessage(id)
  }

  func editMessage(_ id: UUID) {
    guard let diagram, let frame = preview?.messageFrames[id],
      let event = diagram.sequence?.orderedEvents.first(where: { $0.id == id })
    else { return }
    let text = event.text ?? ""
    selection = nil
    selectedConnection = id
    captionEdit = CaptionEdit(
      id: id, diagram: diagram.id, center: CGPoint(x: frame.midX, y: frame.minY + 12),
      position: nil, original: text, text: text)
  }

  func startMessage(_ bar: Activation, force: Bool = false) {
    guard !readOnly, let current else { return }
    selection = nil
    connectionTool = "synchronous"
    connectionSource = bar.participant
    quickLink = QuickLink(
      source: bar.participant, revision: revision, diagram: current, messageY: bar.frame.midY,
      activation: bar, forceCall: force)
  }

  func reply(to bar: Activation) {
    guard let caller = bar.caller, let project else { return }
    startMessage(bar)
    guard let link = quickLink else { return }
    connectionTool = nil
    attempt { try quickMessage(project, link: link, to: caller, at: bar.frame.maxY) }
  }
}
