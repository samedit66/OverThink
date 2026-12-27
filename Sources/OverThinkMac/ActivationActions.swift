import OverThinkCore
import SwiftUI

struct ActivationActions: View {
  let editor: Editor
  let bar: Activation
  let link: QuickLink
  var body: some View {
    HStack(spacing: 10) {
      if let caller = bar.caller, bar.adjustable, !link.forceCall {
        Button {
          editor.reply(to: bar)
        } label: {
          Label(
            localized("reply") + " → " + (editor.elements.first { $0.id == caller }?.name ?? ""),
            systemImage: "arrowshape.turn.up.left")
        }
        Divider().frame(height: 18)
        Button(localized("Nested call")) { editor.startMessage(bar, force: true) }
      } else {
        Text(localized("Select receiver"))
      }
      Button {
        editor.connectionTool = nil
      } label: {
        Image(systemName: "xmark")
      }
      .keyboardShortcut(.cancelAction).help(localized("Cancel"))
    }.font(.system(size: 12)).buttonStyle(.plain).padding(10)
      .foregroundStyle(Brand.ink).background(Brand.paper, in: RoundedRectangle(cornerRadius: 10))
      .overlay { RoundedRectangle(cornerRadius: 10).stroke(Brand.line) }
      .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
  }
}

struct ActivationResize {
  let bar: Activation
  let point: CGPoint
  let diagram, revision: UUID
}

extension Board {
  func resizeActivation(_ resize: ActivationResize, to p: CGPoint, state: CanvasView, commit: Bool)
  {
    let editor = state.editor
    guard !editor.readOnly, editor.revision == resize.revision, editor.current == resize.diagram,
      let project = editor.project
    else { return }
    let dx = p.x - resize.point.x
    let dy = p.y - resize.point.y
    if dragPreview == nil && abs(dx) > max(5 / state.zoom, abs(dy)) {
      activationResize = nil
      beginQuickLink(resize.bar.participant, at: resize.point, side: nil, state: state)
      editor.quickLink?.activation = resize.bar
      updateMarkerDrag(p, state: state)
      if commit { finishQuickLink(at: p, state: state) }
      return
    }
    guard abs(dy) * state.zoom > 3, dy > 0 || (resize.bar.end?.gap ?? 0) > 0 else {
      dragPreview = nil
      needsDisplay = true
      return
    }
    editor.attempt {
      let next = try project.resizing(resize.bar, by: dy, in: resize.diagram)
      if commit {
        try editor.apply(next)
      } else if let diagram = next.diagrams.first(where: { $0.id == resize.diagram }) {
        dragPreview = try OverThinkCore.Preview(
          project: next, diagram: diagram, palette: editor.canvasPalette)
        needsDisplay = true
      }
    }
  }

  func drawActivations(_ c: CGContext, preview: OverThinkCore.Preview, state: CanvasView) {
    guard !preview.activations.isEmpty else { return }
    let editor = state.editor
    let selected = editor.quickLink?.activation?.id ?? editor.selectedConnection
    var related = Set<UUID>()
    c.saveGState()
    defer { c.restoreGState() }
    let accent = NSColor(Brand.violet)
    for bar in preview.activations {
      let rect = bar.frame
      if bar.id == selected || (bar.reply != nil && bar.reply == selected)
        || bar.parent.map(related.contains) == true
      {
        related.insert(bar.id)
        c.setStrokeColor(accent.cgColor)
        c.setLineWidth(2 / state.zoom)
        c.stroke(rect)
        c.setStrokeColor(accent.withAlphaComponent(0.23).cgColor)
        c.setLineWidth(7 / state.zoom)
        for id in [bar.id, bar.reply].compactMap({ $0 }) {
          if let points = preview.connectionPoints(id) {
            c.addLines(between: points)
            c.strokePath()
          }
        }
      }
      if !editor.readOnly && bar.adjustable {
        let handle = CGRect(
          x: rect.midX - 6 / state.zoom, y: rect.maxY - 2 / state.zoom, width: 12 / state.zoom,
          height: 4 / state.zoom)
        c.setFillColor(NSColor(Brand.paper).cgColor)
        c.setStrokeColor(accent.cgColor)
        c.setLineWidth(1 / state.zoom)
        c.addPath(
          CGPath(
            roundedRect: handle, cornerWidth: 2 / state.zoom, cornerHeight: 2 / state.zoom,
            transform: nil))
        c.drawPath(using: .fillStroke)
      }
    }
  }
}
