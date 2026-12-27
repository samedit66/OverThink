import OverThinkCore
import SwiftUI

struct CaptionEdit {
  let id, diagram: UUID
  let center: CGPoint
  let position: Double?
  let original: String
  var text: String
}

extension Editor {
  func finishCaption(_ id: UUID) {
    guard let draft = captionEdit, draft.id == id else { return }
    captionEdit = nil
    guard draft.diagram == current, draft.text != draft.original,
      !draft.original.isEmpty || !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return }
    if var event = diagram?.sequence?.orderedEvents.first(where: { $0.id == id }) {
      event.text = draft.text.isEmpty ? nil : draft.text
      edit { try $0.updatingEvent(event, in: draft.diagram) }
      return
    }
    edit { try $0.captioning(id, in: draft.diagram, title: draft.text, position: draft.position) }
  }
}

struct ArrowDrag {
  let id: UUID
  let handle: ArrowHandle
  let start: CGPoint
  var point: CGPoint?
}
extension Board {
  func drawHandles(_ context: CGContext, preview: OverThinkCore.Preview, state: CanvasView) {
    guard let id = state.selectedConnection, !state.editor.readOnly else { return }
    context.saveGState()
    defer { context.restoreGState() }
    let accent = NSColor(Brand.violet).cgColor
    func marker(_ point: CGPoint, _ size: Double, _ circle: Bool, _ filled: Bool) {
      let width = size / state.zoom
      let r = CGRect(x: point.x - width / 2, y: point.y - width / 2, width: width, height: width)
      context.setFillColor(filled ? accent : NSColor.textBackgroundColor.cgColor)
      context.setStrokeColor(accent)
      context.setLineWidth(1.5 / state.zoom)
      if circle { context.addEllipse(in: r) } else { context.addRect(r) }
      context.drawPath(using: .fillStroke)
    }
    if let points = preview.handles(id), points.count >= 2 {
      for (i, p) in points.enumerated() {
        let end = i == 0 || i == points.count - 1
        marker(p, end ? 9 : 7, end, end)
      }
      for (_, center) in preview.bendMarkers(id, zoom: state.zoom) {
        marker(center, 6, true, false)
      }
    }
    if case .endpoint = arrowDrag?.handle, let cursor = arrowDrag?.point {
      if let start = arrowDrag?.start {
        context.setStrokeColor(accent)
        context.strokeLineSegments(between: [start, cursor])
      }
      for (key, r) in preview.frames where r.insetBy(dx: -20, dy: -20).contains(cursor) {
        let ellipse = state.editor.project?.subjects[key]?.ellipse == true
        for side in Side.allCases {
          for k in [0.25, 0.5, 0.75] {
            marker(OverThinkCore.Anchor(side, k).point(in: r, ellipse: ellipse), 7, true, false)
          }
        }
        marker(
          OverThinkCore.Anchor.nearest(cursor, in: r).point(in: r, ellipse: ellipse), 10, true, true
        )
      }
    }
  }
  func arrowDown(
    _ id: UUID, at p: CGPoint, double: Bool, state: CanvasView, handle: ArrowHandle? = nil
  ) {
    guard let preview = state.preview, let diagram = state.editor.diagram else { return }
    if diagram.type == .sequence && double {
      if !state.editor.startNote(id) { state.editor.properties = .event(id) }
      return
    }
    let target = handle ?? preview.arrowHandle(id, at: p, tolerance: 7 / state.zoom)
    if double {
      if case .vertex(let i) = target {
        state.editor.edit {
          try $0.editArrow(
            id, in: diagram, preview: preview, handle: .removeBend(i), start: p, point: p)
        }
      } else {
        let title = diagram.route(id).label?.title ?? ""
        let frame = preview.labelFrame(id)
        let center = frame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? p
        state.editor.captionEdit = CaptionEdit(
          id: id, diagram: diagram.id, center: center,
          position: frame == nil ? preview.labelPosition(id, at: p) : nil, original: title,
          text: title)
      }
    } else if let target = target ?? preview.nearestSegment(id, at: p).map(ArrowHandle.segment) {
      arrowDrag = ArrowDrag(id: id, handle: target, start: p)
    } else if diagram.type == .sequence {
      moving = id
    }
  }

  func arrowMoved(_ drag: ArrowDrag, event: NSEvent, state: CanvasView) {
    guard let preview = state.preview, let diagram = state.editor.diagram,
      let project = state.editor.project
    else { return }
    var p = point(event)
    if event.modifierFlags.contains(.shift) {
      if abs(p.x - drag.start.x) > abs(p.y - drag.start.y) {
        p.y = drag.start.y
      } else {
        p.x = drag.start.x
      }
    }
    arrowDrag?.point = p
    if let draft = try? project.editArrow(
      drag.id, in: diagram, preview: preview, handle: drag.handle, start: drag.start, point: p),
      let view = draft.diagrams.first(where: { $0.id == diagram.id })
    {
      dragPreview = try? OverThinkCore.Preview(
        project: draft, diagram: view, palette: state.editor.canvasPalette)
    } else {
      dragPreview = nil
    }
    needsDisplay = true
  }
}
