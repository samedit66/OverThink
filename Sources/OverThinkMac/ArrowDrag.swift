import OverThinkCore
import SwiftUI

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
      context.setFillColor(filled ? accent : NSColor.white.cgColor)
      context.setStrokeColor(accent)
      context.setLineWidth(1.5 / state.zoom)
      if circle { context.addEllipse(in: r) } else { context.addRect(r) }
      context.drawPath(using: .fillStroke)
    }
    if let points = preview.handles(id), points.count >= 2 {
      for (i, p) in points.enumerated() {
        let end = i == 0 || i == points.count - 1
        marker(p, end ? 9 : 7, end, end)
        if i > 0 {
          let a = points[i - 1]
          if hypot(p.x - a.x, p.y - a.y) * state.zoom > 36 {
            marker(CGPoint(x: (a.x + p.x) / 2, y: (a.y + p.y) / 2), 6, true, false)
          }
        }
      }
    }
    if case .endpoint = arrowDrag?.handle, let cursor = arrowDrag?.point {
      if let start = arrowDrag?.start {
        context.setStrokeColor(accent)
        context.strokeLineSegments(between: [start, cursor])
      }
      for (key, r) in preview.frames where r.insetBy(dx: -20, dy: -20).contains(cursor) {
        let ellipse = state.editor.project?.subjects[key]?.actor == false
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
      state.editor.properties = .event(id)
      return
    }
    if let handle = handle ?? preview.arrowHandle(id, at: p, tolerance: 7 / state.zoom)
      ?? preview.nearestSegment(id, at: p).map(ArrowHandle.segment)
    {
      if double && handle != .label {
        state.editor.edit {
          try $0.editArrow(
            id, in: diagram, preview: preview, handle: handle, start: p, point: p, doubleClick: true
          )
        }
      } else {
        arrowDrag = ArrowDrag(id: id, handle: handle, start: p)
      }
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
      dragPreview = try? OverThinkCore.Preview(project: draft, diagram: view, palette: .editor)
    } else {
      dragPreview = nil
    }
    needsDisplay = true
  }
}
