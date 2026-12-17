import Foundation

package struct Compartment {
  static let inset = 8.0
  static let rowHeight = 22.0
  static func height(_ count: Int) -> Double {
    max(26, Double(count) * rowHeight + 2 * inset)
  }

  package let kind: Member.Kind
  package let frame: CGRect
  package let rows: [UUID]

  package func member(at point: CGPoint) -> UUID? {
    guard frame.contains(point) else { return nil }
    let index = Int(floor((point.y - frame.minY - Self.inset) / Self.rowHeight))
    return rows.indices.contains(index) ? rows[index] : nil
  }
}

extension Scene {
  mutating func classes(_ diagram: Diagram, _ project: Project) throws -> [Box] {
    var boxes: [Box] = []
    let startX = diagram.containers?.map(\.rect.maxX).max().map { $0 + 96 } ?? 0
    var x = startX
    var y = 0.0
    var rowHeight = 0.0
    let columns = max(3, Int(ceil(sqrt(Double(diagram.nodes.count)))))
    var column = 0
    for node in diagram.nodes.sorted(by: { $0.x != nil && $1.x == nil }) {
      guard let item = project.classes[node.elementId] else { throw ProjectError("Unknown class") }
      let style = node.resolved(project)
      var captions = item.stereotypes ?? []
      if item.kind != .class { captions.insert(item.kind.rawValue, at: 0) }
      let caption = captions.map { "«\($0)»" }.joined(separator: " ")
      let members = (item.members ?? []).filter { !(node.hiddenMembers ?? []).contains($0.id) }
      var sections: [(kind: Member.Kind, rows: [Member])] = []
      if node.hideAttributes != true {
        sections.append((.attribute, members.filter { $0.kind != .operation }))
      }
      if node.hideOperations != true {
        sections.append((.operation, members.filter { $0.kind == .operation }))
      }
      let title =
        node.container != nil ? item.name : item.package.map { $0 + "::" + item.name } ?? item.name
      let width = max(
        node.width ?? 176, measure(title, 16, true) + 40, measure(caption, 13) + 40,
        (sections.flatMap { $0.rows }.map { measure(project.signature($0)) }.max() ?? 0) + 32)
      let header = caption.isEmpty ? 50.0 : 68.0
      let height = max(
        node.height ?? 76,
        header + sections.reduce(0.0) { $0 + Compartment.height($1.rows.count) })
      var rect = CGRect(x: node.x ?? x, y: node.y ?? y, width: width, height: height)
      guard [rect.minX, rect.maxX, rect.minY, rect.maxY].allSatisfy({ abs($0) < 1e9 }) else {
        throw ProjectError("Invalid frame")
      }
      if node.x == nil, let owner = diagram.containers?.first(where: { $0.id == node.container }) {
        rect.origin = freeOrigin(rect, inside: owner)
      } else if node.x == nil {
        var occupiedColumns = column
        var rowBottom = y + rowHeight
        while let other = boxes.first(where: { $0.rect.insetBy(dx: -90, dy: -60).intersects(rect) })
        {
          occupiedColumns += 1
          rowBottom = max(rowBottom, other.rect.maxY)
          if occupiedColumns >= columns {
            y = rowBottom + 96
            rect.origin = CGPoint(x: startX, y: y)
            occupiedColumns = 0
            rowHeight = 0
          } else {
            rect.origin.x = other.rect.maxX + 112
          }
        }
        x = rect.maxX + 112
        rowHeight = max(rowHeight, height)
        column = occupiedColumns + 1
        if column >= columns {
          x = startX
          y += rowHeight + 96
          rowHeight = 0
          column = 0
        }
      }
      for other in boxes where other.rect.intersects(rect) {
        warnings.append("Overlap: \(other.item.id) and \(item.id)")
      }
      boxes.append(Box(item: item, rect: rect))
      frames[item.id] = rect
      shapes.append(
        .box(
          rect,
          fill: style?.fill
            ?? (caption.isEmpty ? "#FFFFFF" : palette.fill),
          stroke: style?.stroke ?? palette.accent, width: style?.lineWidth ?? 1.5))
      let center = sections.isEmpty ? rect.midY : rect.minY + header / 2
      if !caption.isEmpty {
        centered(caption, rect.midX, center - 8, 13, false, style?.text ?? palette.accent)
      }
      centered(
        title, rect.midX, center + (caption.isEmpty ? 6 : 14), 16, true,
        style?.text ?? palette.foreground)
      var baseline = rect.minY + header
      for (index, section) in sections.enumerated() {
        let bottom =
          index == sections.count - 1
          ? rect.maxY : baseline + Compartment.height(section.rows.count)
        compartments[item.id, default: []].append(
          Compartment(
            kind: section.kind,
            frame: CGRect(x: rect.minX, y: baseline, width: rect.width, height: bottom - baseline),
            rows: section.rows.map(\.id)))
        shapes.append(
          .path(
            [CGPoint(x: rect.minX, y: baseline), CGPoint(x: rect.maxX, y: baseline)],
            stroke: style?.stroke ?? palette.foreground, width: 1))
        baseline += Compartment.inset
        for member in section.rows {
          shapes.append(
            .text(
              project.signature(member), CGPoint(x: rect.minX + 14, y: baseline + 16),
              ink: style?.text ?? palette.foreground))
          baseline += Compartment.rowHeight
        }
        baseline = bottom
      }
    }
    var lines: [CGRect] = []
    var labels: [CGRect] = []
    for id in diagram.relations {
      guard let edge = project.relations[id], let a = frames[edge.from], let b = frames[edge.to]
      else { continue }
      let route = diagram.routes?.first { $0.relationId == id }
      let edgeStyle = route?.resolved(project)
      let fallback = connector(a, b, route?.points ?? [], id, lines)
      let geometry = ArrowGeometry(
        a, b, route: route, style: edgeStyle, fallback: fallback, lane: lane(edge.from, edge.to))
      vertices[id] = geometry.vertices
      let points = geometry.path
      let segments = segments(points)
      if segments.contains(where: { r in lines.contains { crosses(r, $0) } }) {
        warnings.append("Route intersection: \(id)")
      }
      if segments.contains(where: { part in labels.contains(where: part.intersects) }) {
        warnings.append("Route crosses label: \(id)")
      }
      lines += segments
      let firstShape = shapes.count
      arrow(points, edge.kind, id: id, style: edgeStyle, crossings: diagram.crossings ?? .normal)
      caption(
        route?.label?.title ?? "", id: id, options: route?.label,
        color: edgeStyle?.text ?? palette.foreground)
      for (end, p, q) in [
        (edge.fromEnd, points[0], points[1]),
        (edge.toEnd, points[points.count - 1], points[points.count - 2]),
      ] {
        let text = [end?.role, end?.multiplicity].compactMap { $0 }.joined(separator: " ")
        if !text.isEmpty {
          let tx = p.x + (q.x < p.x ? -measure(text, 12) - 8 : 8)
          let ty = p.y + (q.y > p.y ? 22 : -10)
          let positions = [
            CGPoint(x: tx, y: ty), CGPoint(x: tx, y: p.y + 22), CGPoint(x: tx, y: p.y - 28),
            CGPoint(x: tx, y: p.y + 40),
          ]
          let candidates = positions.map {
            Shape.text(text, $0, size: 12, ink: edgeStyle?.text ?? palette.foreground)
          }
          let chosen = candidates.first { shape in
            let rect = shape.frame.insetBy(dx: -1, dy: -1)
            return !frames.values.contains(where: rect.intersects)
              && !labels.contains(where: rect.intersects) && !lines.contains(where: rect.intersects)
          }
          if chosen == nil { warnings.append("Label overlap: \(id)") }
          let label = chosen ?? candidates[0]
          labels.append(label.frame)
          shapes.append(label)
        }
      }
      relationShapes.append((id, Array(shapes[firstShape...])))
    }
    return boxes
  }

  // Segments include one point of padding. Shared ports and bends aren't crossings.
  private func crosses(_ a: CGRect, _ b: CGRect) -> Bool {
    let h = a.width > a.height ? a : b
    let v = a.width > a.height ? b : a
    return h.width > h.height && v.height > v.width && v.midX > h.minX + 1 && v.midX < h.maxX - 1
      && h.midY > v.minY + 1 && h.midY < v.maxY - 1
  }

  private func segments(_ path: [CGPoint]) -> [CGRect] {
    zip(path, path.dropFirst()).compactMap { p, q in
      guard p != q else { return nil }
      return CGRect(
        x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y)
      ).insetBy(dx: -1, dy: -1)
    }
  }

  private mutating func connector(
    _ a: CGRect, _ b: CGRect, _ via: [Route.Point], _ id: UUID, _ previous: [CGRect]
  )
    -> [CGPoint]
  {
    let right = CGPoint(x: a.maxX, y: a.midY)
    let left = CGPoint(x: b.minX, y: b.midY)
    if let first = via.first, let last = via.last {
      let start = first.x < a.midX ? CGPoint(x: a.minX, y: a.midY) : right
      let end = last.x > b.midX ? CGPoint(x: b.maxX, y: b.midY) : left
      var path = [start]
      var cursor = start
      for point in via {
        let next = CGPoint(x: point.x, y: point.y)
        if cursor.x != next.x && cursor.y != next.y { path.append(CGPoint(x: next.x, y: cursor.y)) }
        path.append(next)
        cursor = next
      }
      if cursor.y != end.y { path.append(CGPoint(x: cursor.x, y: end.y)) }
      path.append(end)
      if segments(path).contains(where: { segment in
        frames.values.contains { $0 != a && $0 != b && segment.intersects($0) }
      }) {
        warnings.append("Manual route crosses an obstacle: \(id)")
      }
      return path
    }
    if a == b {
      return [
        right, CGPoint(x: a.maxX + 32, y: a.midY), CGPoint(x: a.maxX + 32, y: a.minY - 24),
        CGPoint(x: a.midX, y: a.minY - 24), CGPoint(x: a.midX, y: a.minY),
      ]
    }
    let h1 = a.midX < b.midX ? right : CGPoint(x: a.minX, y: a.midY)
    let h2 = a.midX < b.midX ? left : CGPoint(x: b.maxX, y: b.midY)
    let v1 = CGPoint(x: a.midX, y: a.midY < b.midY ? a.maxY : a.minY)
    let v2 = CGPoint(x: b.midX, y: a.midY < b.midY ? b.minY : b.maxY)
    func horizontal(_ x: CGFloat) -> [CGPoint] {
      [h1, CGPoint(x: x, y: h1.y), CGPoint(x: x, y: h2.y), h2]
    }
    func vertical(_ y: CGFloat) -> [CGPoint] {
      [v1, CGPoint(x: v1.x, y: y), CGPoint(x: v2.x, y: y), v2]
    }
    var candidates: [[CGPoint]] = []
    if a.maxX < b.minX || b.maxX < a.minX { candidates.append(horizontal((h1.x + h2.x) / 2)) }
    if a.maxY < b.minY || b.maxY < a.minY { candidates.append(vertical((v1.y + v2.y) / 2)) }
    // Give parallel relations separate hit targets when the default ports coincide.
    for delta: CGFloat in [24, -24] {
      if h1.y == h2.y, abs(h1.x - h2.x) > 24, min(a.height, b.height) >= 72 {
        candidates.append([CGPoint(x: h1.x, y: h1.y + delta), CGPoint(x: h2.x, y: h2.y + delta)])
      }
      if v1.x == v2.x, abs(v1.y - v2.y) > 24, min(a.width, b.width) >= 72 {
        candidates.append([CGPoint(x: v1.x + delta, y: v1.y), CGPoint(x: v2.x + delta, y: v2.y)])
      }
    }
    let top = min(a.minY, b.minY) - 36
    let bottom = max(a.maxY, b.maxY) + 36
    for y in [top, bottom] {
      candidates.append([
        CGPoint(x: a.midX, y: y == top ? a.minY : a.maxY), CGPoint(x: a.midX, y: y),
        CGPoint(x: b.midX, y: y), CGPoint(x: b.midX, y: y == top ? b.minY : b.maxY),
      ])
    }
    // Leave each row through its own gap and use a shared vertical corridor.
    let outerLeft = (frames.values.map(\.minX).min() ?? 0) - 40
    let outerRight = (frames.values.map(\.maxX).max() ?? 0) + 40
    for x in [a.minX - 36, a.maxX + 36, b.minX - 36, b.maxX + 36, outerLeft, outerRight] {
      let firstY = v1.y + (a.midY < b.midY ? 32 : -32)
      let lastY = v2.y + (a.midY < b.midY ? -32 : 32)
      candidates.append([
        v1, CGPoint(x: v1.x, y: firstY), CGPoint(x: x, y: firstY), CGPoint(x: x, y: lastY),
        CGPoint(x: v2.x, y: lastY), v2,
      ])
    }
    var winner: [CGPoint]?
    var best = Double.infinity
    for path in candidates {
      let parts = segments(path)
      guard
        parts.allSatisfy({ part in
          !frames.values.contains { $0.insetBy(dx: 1, dy: 1).intersects(part) }
        })
      else { continue }
      var score = Double(parts.count) * 24 + (path.count == 2 ? 40 : 0)
      for part in parts {
        score += part.width + part.height
        for existing in previous where existing.intersects(part) {
          let overlap = part.intersection(existing)
          if max(overlap.width, overlap.height) > 6 {
            score += 150
          } else if crosses(part, existing) {
            score += 80
          }
        }
        if score >= best { break }
      }
      if score < best {
        best = score
        winner = path
      }
    }
    if let winner { return winner }
    warnings.append("Route crosses an obstacle: \(id)")
    return candidates[0]
  }
}
