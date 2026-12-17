import Foundation

extension Scene {
  func freeOrigin(_ rect: CGRect, inside box: Container) -> CGPoint {
    var r = rect
    r.origin = CGPoint(x: box.x + 32, y: box.y + 60)
    while let other = frames.values.first(where: { $0.insetBy(dx: -42, dy: -42).intersects(r) }) {
      r.origin.y = other.maxY + 56
    }
    return r.origin
  }

  mutating func backgrounds(_ diagram: Diagram) {
    var background: [Shape] = []
    for group in diagram.containers ?? [] {
      var r = group.rect
      for node in diagram.nodes where node.container == group.id {
        if let frame = frames[node.elementId] {
          r.size.width = max(r.width, frame.maxX + 24 - r.minX)
          r.size.height = max(r.height, frame.maxY + 24 - r.minY)
        }
      }
      let w = measure(group.name, 15, true) + 36
      r.size.width = max(w + 20, r.width)
      containerFrames[group.id] = r
      let x = r.minX
      let y = r.minY
      if diagram.type == .class {
        background.append(
          .path(
            [
              CGPoint(x: x, y: y), CGPoint(x: x + w, y: y), CGPoint(x: x + w, y: y + 28),
              CGPoint(x: r.maxX, y: y + 28), CGPoint(x: r.maxX, y: r.maxY),
              CGPoint(x: x, y: r.maxY), CGPoint(x: x, y: y),
            ], stroke: palette.accent, fill: "#FAF8FF"))
        background.append(
          .path([CGPoint(x: x, y: y + 28), CGPoint(x: x + w, y: y + 28)], stroke: palette.accent))
      } else {
        background.append(.box(r, fill: "#FAF8FF", stroke: palette.accent, radius: 0))
      }
      background.append(
        .text(group.name, CGPoint(x: x + 18, y: y + 20), size: 15, bold: true, ink: palette.accent))
    }
    shapes.insert(contentsOf: background, at: 0)
  }

  mutating func useCases(_ diagram: Diagram, _ project: Project) {
    let left = diagram.containers?.map(\.x).min() ?? 260
    let right = diagram.containers?.map(\.rect.maxX).max() ?? 0
    for node in diagram.nodes.sorted(by: { $0.x != nil && $1.x == nil }) {
      guard let item = project.subjects[node.elementId] else { continue }
      var lines = [String]()
      for word in item.name.split(separator: " ") {
        if let line = lines.last, measure(line + " " + word, 15, true) < 175 {
          lines[lines.count - 1] += " " + word
        } else {
          lines.append(String(word))
        }
      }
      if item.abstract == true { lines.insert("«abstract»", at: 0) }
      if let points = item.points, !points.isEmpty { lines += ["Extension points"] + points }
      let w = (lines.map { measure($0, 15, true) }.max() ?? 0) + 32
      let h = Double(lines.count) * 20
      var r = CGRect(
        x: node.x ?? (item.actor ? left - 224 : right + 120), y: node.y ?? 24,
        width: item.actor ? max(w, 108) : max(184, w * 1.35),
        height: item.actor ? h + 84 : max(86, h * 1.55 + 32))
      if node.x == nil {
        if let owner = diagram.containers?.first(where: { $0.id == node.container }) {
          r.origin = freeOrigin(r, inside: owner)
        } else {
          while let other = frames.values.first(where: {
            $0.insetBy(dx: -36, dy: -56).intersects(r)
          }) { r.origin.y = other.maxY + 72 }
        }
      }
      frames[item.id] = r
      let style = node.style.flatMap { project.document.styles?[$0] }
      let stroke = style?.stroke ?? palette.accent
      let fill = style?.fill ?? palette.fill
      let x = r.midX
      let y = r.minY
      var baseline = r.midY - h / 2 + 15
      if item.actor && item.rectangle != true {
        shapes.append(.ellipse(CGRect(x: x - 11, y: y, width: 22, height: 22), fill, stroke))
        for path in [
          [CGPoint(x: x, y: y + 22), CGPoint(x: x, y: y + 48)],
          [CGPoint(x: x - 22, y: y + 32), CGPoint(x: x + 22, y: y + 32)],
          [CGPoint(x: x - 18, y: y + 70), CGPoint(x: x, y: y + 48), CGPoint(x: x + 18, y: y + 70)],
        ] { shapes.append(.path(path, stroke: stroke, width: 2)) }
        baseline = y + 90
      } else if item.actor {
        shapes.append(.box(r, fill: fill, stroke: stroke, radius: 0))
        centered("«actor»", x, y + 30)
        baseline += 12
      } else {
        shapes.append(.ellipse(r, fill, stroke))
      }
      for line in lines {
        if line == "Extension points" && item.points?.isEmpty == false {
          shapes.append(
            .path(
              [
                CGPoint(x: x - r.width * 0.39, y: baseline - 15),
                CGPoint(x: x + r.width * 0.39, y: baseline - 15),
              ], stroke: stroke, width: 1))
          centered(line, x, baseline, 12, false, stroke)
        } else {
          centered(line, x, baseline, 15, true, style?.text)
        }
        baseline += 20
      }
    }
    for id in diagram.relations {
      guard let edge = project.links[id], let a = frames[edge.from], let b = frames[edge.to] else {
        continue
      }
      func port(_ r: CGRect, _ other: CGRect, _ actor: Bool) -> CGPoint {
        let dx = other.midX - r.midX
        let dy = other.midY - r.midY
        let u = abs(dx) / r.width
        let v = abs(dy) / r.height
        let d = 2 * max(0.001, actor ? max(u, v) : hypot(u, v))
        return CGPoint(x: r.midX + dx / d, y: r.midY + dy / d)
      }
      func endpoint(_ r: CGRect, _ id: UUID) -> CGRect {
        guard let item = project.subjects[id], item.actor, item.rectangle != true else { return r }
        return CGRect(x: r.midX - 22, y: r.minY, width: 44, height: 70)
      }
      let source = endpoint(a, edge.from)
      let target = endpoint(b, edge.to)
      let p = port(source, target, project.subjects[edge.from]?.actor == true)
      let q = port(target, source, project.subjects[edge.to]?.actor == true)
      let first = shapes.count
      arrow(
        [p, q],
        edge.kind == .association
          ? .association : edge.kind == .generalization ? .generalization : .dependency)
      if [.extend, .include].contains(edge.kind) {
        let x = (p.x + q.x) / 2
        let y = (p.y + q.y) / 2
        let label = "«" + edge.kind.rawValue + "»"
        let width = measure(label, 13) + 12
        shapes.append(
          .box(
            CGRect(x: x - width / 2, y: y - 11, width: width, height: 22), stroke: "#FFFFFF",
            width: 0))
        centered(label, x, y + 5, 13, false, palette.accent)
        if edge.showCondition != false, let condition = edge.condition {
          centered("[" + condition + "]", x, y + 25, 12)
        }
      }
      relationShapes.append((id, Array(shapes[first...])))
    }
  }
}
