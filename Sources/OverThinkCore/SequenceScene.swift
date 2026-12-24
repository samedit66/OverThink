import Foundation

extension Scene {
  mutating func sequence(_ seq: SequenceDiagram, _ project: Project) {
    let colors = palette
    let ink = colors.foreground
    let accent = colors.accent
    var next = 0.0
    var centers = [UUID: Double]()
    var requiredSpacing = [UUID: Double]()
    let order = Dictionary(uniqueKeysWithValues: seq.participants.enumerated().map { ($1.id, $0) })
    for event in seq.orderedEvents {
      guard let from = event.from, let to = event.to, let i = order[from], let j = order[to], i != j
      else { continue }
      let target = seq.participants[max(i, j)].id
      let width = measure(project.message(event)) + (seq.numbered == true ? 90 : 36)
      requiredSpacing[target] = max(requiredSpacing[target] ?? 0, width / Double(abs(i - j)))
    }
    var previousX: Double?
    let fixed = seq.participants.compactMap { p -> CGRect? in
      guard let x = p.x else { return nil }
      return CGRect(
        x: x, y: 0, width: max(164, measure(project.lifelineLabel(p), 16, true) + 40), height: 64)
    }
    for p in seq.participants {
      let name = project.lifelineLabel(p)
      let width = max(164, measure(name, 16, true) + 40)
      if let previousX { next = max(next, previousX + (requiredSpacing[p.id] ?? 0) - width / 2) }
      var rect = CGRect(x: p.x ?? next, y: 0, width: width, height: 64)
      if p.x == nil {
        while let other = fixed.first(where: { $0.insetBy(dx: -90, dy: 0).intersects(rect) }) {
          rect.origin.x = other.maxX + 160
        }
      }
      if frames.values.contains(where: { $0.intersects(rect) }) {
        warnings.append("Participant overlap: \(p.id)")
      }
      frames[p.id] = rect
      centers[p.id] = rect.midX
      previousX = rect.midX
      next = max(next, rect.maxX + 160)
    }
    let left = (frames.values.map(\.minX).min() ?? 0) - 20
    let right = (frames.values.map(\.maxX).max() ?? 0) + 20
    var y = 110.0
    var number = 0
    var starts = [UUID: [Double]]()
    var ends = [UUID: Double]()
    var seen = Set<UUID>()
    var behind: [Shape] = []
    func close(_ id: UUID) {
      guard let x = centers[id], let start = starts[id]?.popLast() else { return }
      let offset = Double(starts[id]?.count ?? 0) * 5
      behind.append(
        .box(
          CGRect(x: x - 6 + offset, y: start, width: 12, height: max(8, y - start)),
          fill: colors.activation, stroke: accent, width: 1, radius: 1))
    }
    func renderEvents(_ events: [SequenceDiagram.Event], _ depth: Int, _ scene: inout Scene) {
      for event in events {
        let edgeStyle =
          event.kind == .note ? colors.readable(event.resolved(project)) : event.resolved(project)
        y += event.gap ?? 0
        if let branches = event.branches {
          let start = y - 20
          let inset = min(Double(depth) * 12, (right - left) / 4)
          let x = left + inset
          let title = event.kind.rawValue + (event.collapsed == true ? " …" : "")
          if event.collapsed != true {
            for (index, branch) in branches.enumerated() {
              if index > 0 {
                scene.shapes.append(
                  .path(
                    [CGPoint(x: x, y: y - 14), CGPoint(x: right - inset, y: y - 14)], dash: true,
                    stroke: edgeStyle?.stroke ?? accent, width: edgeStyle?.lineWidth ?? 1))
                y += 6
              }
              if let condition = branch.condition {
                if measure("[\(condition)]", 13) + 32 > right - left - 2 * inset {
                  scene.warnings.append("Guard exceeds fragment: \(event.id)")
                }
                scene.shapes.append(
                  .text(
                    "[\(condition)]", CGPoint(x: x + 16, y: y + (index == 0 ? 17 : 0)), size: 13,
                    ink: edgeStyle?.text ?? accent))
              }
              y += 44
              renderEvents(branch.events, depth + 1, &scene)
            }
          } else {
            y += 40
          }
          scene.interactionFrame(
            CGRect(x: x, y: start, width: right - left - 2 * inset, height: y - start - 20),
            title: title, ink: edgeStyle?.stroke ?? accent, width: edgeStyle?.lineWidth ?? 1,
            textColor: edgeStyle?.text)
          y += 30
          continue
        }
        guard let to = event.to, let x = centers[to], var receiver = scene.frames[to] else {
          continue
        }
        let firstUse = seen.insert(to).inserted
        switch event.kind {
        case .activate: starts[to, default: []].append(y - 18)
        case .deactivate: close(to)
        case .note:
          let lines = NoteLines(event.text ?? "")
          let rect = CGRect(
            x: x - lines.width / 2, y: y - 24, width: lines.width, height: 36 + lines.extraHeight)
          scene.messageFrames[event.id] = rect
          scene.shapes += lines.shapes(
            in: rect, fill: edgeStyle?.fill ?? colors.noteFill,
            stroke: edgeStyle?.stroke ?? colors.noteStroke, width: edgeStyle?.lineWidth ?? 1.5)
          lines.draw(in: &scene, x: x, baseline: y, color: edgeStyle?.text)
          y += 52 + lines.extraHeight
        default:
          guard let from = event.from, let origin = centers[from] else { continue }
          seen.insert(from)
          number += 1
          let text = (seq.numbered == true ? "\(number). " : "") + project.message(event)
          var targetX = x
          if event.kind == .create {
            if firstUse && from != to {
              receiver.origin.y = y - receiver.height / 2
              scene.frames[to] = receiver
              targetX = origin < x ? receiver.minX : receiver.maxX
            } else {
              scene.warnings.append("Creation after lifeline start: \(event.id)")
            }
          }
          if seq.autoActivate == true && event.kind == .synchronous {
            starts[to, default: []].append(y)
          }
          if seq.autoActivate == true && event.kind == .reply { close(from) }
          let start = CGPoint(x: origin, y: y)
          scene.messageFrames[event.id] = CGRect(
            x: min(origin, targetX), y: y - 28, width: max(54, abs(origin - targetX)), height: 36)
          let firstShape = scene.shapes.count
          var points = [start]
          if origin == x {
            if event.label == nil {
              scene.labelFrames[event.id] = CGRect(
                x: x + 14, y: y - 24, width: measure(text), height: 18)
              scene.shapes.append(
                .text(text, CGPoint(x: x + 14, y: y - 10), ink: edgeStyle?.text ?? ink))
            }
            points.append(CGPoint(x: x + 54, y: y))
            y += 30
            points.append(CGPoint(x: x + 54, y: y))
          } else {
            if measure(text) + 16 > abs(targetX - origin) {
              scene.warnings.append("Long message: \(event.id)")
            }
            if event.label == nil {
              let mid = (origin + targetX) / 2
              scene.centered(text, mid, y - 10, 14, false, edgeStyle?.text ?? ink)
              scene.labelFrames[event.id] = CGRect(
                x: mid - measure(text) / 2, y: y - 24, width: measure(text), height: 18)
            }
          }
          points.append(CGPoint(x: targetX, y: y))
          scene.arrow(
            points,
            event.kind == .reply || event.kind == .create ? .dependency : .directedAssociation,
            id: event.id, style: edgeStyle,
            solid: event.kind == .synchronous || event.kind == .self)
          if event.label != nil {
            var label = event.label ?? ArrowLabel()
            label.size = label.size ?? 14
            scene.caption(
              text, id: event.id, options: label, color: edgeStyle?.text ?? ink, offset: -15,
              background: false)
          }
          if event.kind == .destroy {
            ends[to] = y
            while starts[to]?.isEmpty == false { close(to) }
            scene.centered("×", x, y + 7, 24, true)
          }
          scene.relationShapes.append((event.id, Array(scene.shapes[firstShape...])))
          y += 58
        }
      }
    }
    renderEvents(seq.events, 0, &self)
    for p in seq.participants {
      guard let rect = frames[p.id] else { continue }
      let x = rect.midX
      while starts[p.id]?.isEmpty == false { close(p.id) }
      behind.insert(
        .path(
          [CGPoint(x: x, y: rect.maxY), CGPoint(x: x, y: ends[p.id] ?? y)], dash: true,
          stroke: colors.lifeline, width: 1), at: 0)
      let style = palette.readable(p.resolved(project))
      shapes.append(
        .box(
          rect, fill: style?.fill ?? colors.fill, stroke: style?.stroke ?? accent,
          width: style?.lineWidth ?? 1.5, radius: 0))
      if p.kind != .participant {
        centered("«\(p.kind.rawValue)»", x, rect.minY + 24, 12, false, style?.text ?? accent)
      }
      centered(
        project.lifelineLabel(p), x, rect.minY + (p.kind == .participant ? 38 : 46),
        16, true, style?.text ?? ink)
    }
    shapes.insert(contentsOf: behind, at: 0)
  }

  mutating func frameSequence(named name: String) {
    let bounds = shapes.reduce(CGRect.null) { $0.union($1.frame) }
    if !bounds.isNull {
      let title = "sd \(name)"
      interactionFrame(
        CGRect(
          x: bounds.minX - 20, y: bounds.minY - 38,
          width: max(bounds.width + 40, measure(title, 14, true) + 50), height: bounds.height + 58),
        title: title, ink: palette.foreground, width: 1)
    }
  }
}
