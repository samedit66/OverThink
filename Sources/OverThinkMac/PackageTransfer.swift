import OverThinkCore
import SwiftUI

struct PackageControl: View {
  let editor: Editor

  var body: some View {
    if !editor.readOnly, let diagram = editor.diagram, diagram.type == .class,
      let boxes = diagram.containers, !boxes.isEmpty, let preview = editor.preview,
      let project = editor.project, let id = editor.selection, editor.selectedObjects.count == 1,
      let node = diagram.nodes.first(where: { $0.elementId == id }),
      let item = project.document.model.classes.first(where: { $0.id == id }),
      item.enclosingClassId == nil
    {
      let current = boxes.first { $0.id == node.container }
      Menu {
        Button(localized("No package")) {
          editor.edit {
            if current == nil { return try $0.scoped(id, package: nil, enclosing: nil) }
            return try preview.movingClass(id, to: nil, in: diagram, project: $0)
          }
        }.disabled(current == nil && item.package == nil)
        Divider()
        ForEach(boxes, id: \.id) { box in
          if box.collapsed != true && preview.containerFrames[box.id] != nil {
            Button(project.packageName(box)) {
              editor.edit { try preview.movingClass(id, to: box, in: diagram, project: $0) }
            }.disabled(current?.id == box.id)
          }
        }
      } label: {
        Label(
          item.package ?? current.map(project.packageName) ?? localized("No package"),
          systemImage: "folder")
      }.menuStyle(.borderlessButton).frame(maxWidth: 160).help(localized("Package"))
      Button {
        editor.keepPackage.toggle()
      } label: {
        Label(localized("Keep package"), systemImage: "option")
          .padding(.horizontal, 6).padding(.vertical, 3)
          .foregroundStyle(editor.keepPackage ? Brand.violet : Brand.sub)
          .background(
            Brand.violet.opacity(editor.keepPackage ? 0.12 : 0),
            in: RoundedRectangle(cornerRadius: 5))
      }.help(localized("Keep package"))
    }
  }
}

extension Board {
  func drawPackageDrop(_ c: CGContext, state: CanvasView) {
    guard let movement, let id = draggedID, let diagram = state.editor.diagram,
      let project = state.editor.project, let drop = movement.packageDrop(for: id, in: diagram)
    else { return }
    c.saveGState()
    defer { c.restoreGState() }
    let zoom = state.zoom
    let accent = NSColor(Brand.violet)
    func outline(_ rect: CGRect, dashed: Bool) {
      let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
      c.setLineDash(phase: 0, lengths: dashed ? [6 / zoom, 4 / zoom] : [])
      c.setStrokeColor(accent.withAlphaComponent(dashed ? 0.68 : 1).cgColor)
      c.setLineWidth(2 / zoom)
      c.setFillColor(accent.withAlphaComponent(dashed ? 0 : 0.055).cgColor)
      c.addPath(path)
      c.drawPath(using: .fillStroke)
    }
    func mark(_ box: Container?, dashed: Bool) {
      guard let box, var rect = movement.base.containerFrames[box.id] else { return }
      rect.origin.y += 28
      rect.size.height -= 28
      c.saveGState()
      c.addRect(rect.insetBy(dx: -3 / zoom, dy: -3 / zoom).union(drop.frame))
      c.addRect(drop.frame)
      c.clip(using: .evenOdd)
      outline(rect, dashed: dashed)
      c.restoreGState()
    }
    let from =
      project.document.model.classes.first(where: { $0.id == id })?.package
      ?? drop.source.map(project.packageName)
    let to = drop.target.map(project.packageName)
    let text: String
    if drop.keeping {
      text = "⌥ " + localized("Keep package") + " · " + (from ?? localized("No package"))
    } else {
      mark(drop.target, dashed: false)
      let center = CGPoint(x: drop.frame.midX, y: drop.frame.midY)
      c.setFillColor(accent.cgColor)
      c.fillEllipse(in: CGRect(origin: center, size: .zero).insetBy(dx: -4 / zoom, dy: -4 / zoom))
      guard drop.source?.id != drop.target?.id else { return }
      mark(drop.source, dashed: true)
      if drop.frame != drop.landing { outline(drop.landing, dashed: true) }
      switch (from, to) {
      case (let a?, let b?): text = a + " → " + b
      case (let a?, nil): text = localized("Move out of package") + " " + a
      case (nil, let b?): text = localized("Move into package") + " " + b
      default: return
      }
    }
    c.scaleBy(x: 1 / zoom, y: 1 / zoom)
    c.setLineDash(phase: 0, lengths: [])
    let label = NSAttributedString(
      string: text,
      attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(Brand.ink),
      ])
    let size = label.size()
    let x = max(
      6 - state.offset.width,
      min(
        drop.frame.midX * zoom - size.width / 2 - 9,
        bounds.width - state.offset.width - size.width - 24))
    var y = drop.frame.minY * zoom - 35
    if y + state.offset.height < 4 { y = drop.frame.maxY * zoom + 10 }
    let rect = CGRect(x: x, y: y, width: size.width + 18, height: size.height + 10)
    c.setLineWidth(1)
    c.setStrokeColor(accent.withAlphaComponent(0.5).cgColor)
    c.setFillColor(NSColor(Brand.paper).cgColor)
    c.addPath(CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil))
    c.drawPath(using: .fillStroke)
    label.draw(at: CGPoint(x: x + 9, y: y + 5))
  }
}
