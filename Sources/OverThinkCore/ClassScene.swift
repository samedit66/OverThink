import Foundation

// Paired local colors keep the preset readable in older v4 clients, which tint the entire box.
package enum ClassHeader: String, CaseIterable {
  case violet = "#8C69E6"
  case blue = "#438DCD"
  case green = "#2AA288"
  case orange = "#D79143"
  case pink = "#DB6986"

  func tint(dark: Bool) -> String {
    switch self {
    case .violet: dark ? "#403554" : "#F0EBFC"
    case .blue: dark ? "#323F56" : "#E8F0F9"
    case .green: dark ? "#24483F" : "#E5F4F1"
    case .orange: dark ? "#503C2C" : "#FAF0E7"
    case .pink: dark ? "#543440" : "#FBEAF0"
    }
  }

  package var appearance: Appearance {
    Appearance(local: Style(fill: tint(dark: false), stroke: rawValue))
  }
  package static func preset(_ appearance: Appearance) -> Self? {
    allCases.first { $0.appearance == appearance }
  }
  package static func standard(_ kind: Classifier.Kind) -> Self {
    switch kind {
    case .class: .violet
    case .abstract: .blue
    case .interface: .green
    case .enumeration: .orange
    }
  }
}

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

extension Member {
  var abstractOperation: Bool { kind == .operation && isAbstract == true }
}

extension Scene {
  mutating func classes(
    _ diagram: Diagram, _ project: Project, expansion: Preview.Expansion? = nil,
    move: CanvasMove? = nil
  )
    throws -> [Box]
  {
    var boxes: [Box] = []
    let proxies = diagram.projection(project)
    for box in diagram.orderedContainers where proxies[box.id] == box.id {
      frames[box.id] = box.foldedFrame
    }
    defer { for box in diagram.containers ?? [] { frames[box.id] = nil } }
    let startX = diagram.containers?.map(\.rect.maxX).max().map { $0 + 96 } ?? 0
    var x = startX
    var y = 0.0
    var rowHeight = 0.0
    let columns = max(3, Int(ceil(sqrt(Double(diagram.nodes.count)))))
    var column = 0
    for node in diagram.nodes.sorted(by: { $0.x != nil && $1.x == nil }) {
      if proxies[node.elementId] != nil { continue }
      guard let item = project.classes[node.elementId] else { throw ProjectError("Unknown class") }
      let preset = ClassHeader.preset(node.appearance)
      let style = preset == nil ? palette.readable(node.resolved(project)) : nil
      var captions = item.stereotypes ?? []
      if item.kind == .interface || item.kind == .enumeration {
        captions.insert(item.kind.rawValue, at: 0)
      }
      let caption = captions.map { "«\($0)»" }.joined(separator: " ")
      let members = (item.members ?? []).filter { !(node.hiddenMembers ?? []).contains($0.id) }
      var sections: [(kind: Member.Kind, rows: [Member])] = []
      if node.hideAttributes != true {
        sections.append((.attribute, members.filter { $0.kind == .attribute }))
      }
      if node.hideOperations != true {
        sections.append((.operation, members.filter { $0.kind == .operation }))
      }
      if item.kind == .enumeration {
        sections.removeAll { $0.rows.isEmpty && expansion?.owner != item.id }
      }
      let literals = members.filter { $0.kind == .literal }
      if node.hideAttributes != true && (item.kind == .enumeration || !literals.isEmpty) {
        sections.append((.literal, literals))
      }
      let title = project.classTitle(item, in: diagram, grouped: node.container != nil)
      var inner: [(Classifier, [Member])] = []
      for child in diagram.nodes where proxies[child.elementId] == item.id {
        guard let c = project.classes[child.elementId] else { continue }
        let rows = (c.members ?? []).filter {
          !(child.hiddenMembers ?? []).contains($0.id)
            && ($0.kind == .operation ? child.hideOperations : child.hideAttributes) != true
        }
        inner.append((c, rows.filter { $0.kind != .literal } + rows.filter { $0.kind == .literal }))
      }
      let extra = inner.reduce(CGFloat.zero) { $0 + CGFloat($1.1.count + 1) * 22 + 30 }
      let innerWidth =
        inner.map { child, rows in
          max(
            measure(child.name, 14, true, italic: child.kind == .abstract),
            rows.map { measure(project.diagramLabel($0), italic: $0.abstractOperation) }.max() ?? 0)
        }.max() ?? 0
      let width = max(
        node.width ?? 176, innerWidth + 64,
        measure(title, 16, true, italic: item.kind == .abstract) + 40, measure(caption, 13) + 40,
        (sections.flatMap { $0.rows }.map {
          measure(project.diagramLabel($0), italic: $0.abstractOperation)
        }.max() ?? 0) + 32)
      let header = caption.isEmpty ? 50.0 : 68.0
      let edit = expansion?.owner == item.id ? expansion : nil
      let height =
        (edit?.growth ?? 0)
        + max(
          node.height ?? 76,
          header + extra + sections.reduce(0.0) { $0 + Compartment.height($1.rows.count) })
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
      let roomy =
        caption.isEmpty
        && measure(title, 18, true, italic: item.kind == .abstract) + 60 <= rect.width
      let compact = sections.isEmpty && inner.isEmpty
      let center = compact ? rect.midY : rect.minY + header / 2
      let titleCenter = center + (caption.isEmpty ? 0 : 8)
      let border = palette == .dark ? "#484751" : "#DFDFE7"
      if let style {
        shapes.append(
          .box(
            rect, fill: style.fill ?? (caption.isEmpty ? palette.surface : palette.fill),
            stroke: style.stroke ?? palette.accent, width: style.lineWidth ?? 1.5))
      } else {
        classCard(
          item, color: preset ?? .standard(item.kind), rect: rect,
          header: compact ? rect.height : header, border: border, titleCenter: titleCenter,
          roomy: roomy)
      }
      if !caption.isEmpty {
        centered(
          caption, rect.midX, center - 8, 13, false,
          style?.text ?? palette.accent)
      }
      let baselineY = titleCenter + 6
      if style == nil {
        shapes.append(
          .text(
            title, CGPoint(x: rect.minX + (roomy ? 47 : 32), y: baselineY), size: roomy ? 18 : 16,
            bold: true, ink: palette.foreground, italic: item.kind == .abstract))
      } else {
        centered(
          title, rect.midX, baselineY, 16, true, style?.text ?? palette.foreground,
          italic: item.kind == .abstract)
      }
      classTitles[item.id] = shapes.last?.frame
      let spare =
        rect.height - header - extra - (edit?.growth ?? 0)
        - sections.reduce(0.0) { $0 + Compartment.height($1.rows.count) }
      var baseline = rect.minY + header
      for (index, section) in sections.enumerated() {
        let editing = edit?.kind == section.kind
        let bottom =
          index == sections.count - 1
          ? rect.maxY - extra
          : baseline + Compartment.height(section.rows.count) + (editing ? edit?.growth ?? 0 : 0)
            + (style == nil && index == 0 ? max(0, spare) * 0.75 : 0)
        compartments[item.id, default: []].append(
          Compartment(
            kind: section.kind,
            frame: CGRect(x: rect.minX, y: baseline, width: rect.width, height: bottom - baseline),
            rows: section.rows.map(\.id)))
        shapes.append(
          .path(
            [CGPoint(x: rect.minX, y: baseline), CGPoint(x: rect.maxX, y: baseline)],
            stroke: style?.stroke ?? (palette == .dark ? style?.text : nil)
              ?? (style == nil ? border : palette.foreground),
            width: 1))
        if editing {
          baseline = bottom
          continue
        }
        baseline += Compartment.inset
        for member in section.rows {
          let label = project.diagramLabel(member)
          let spaced =
            member.visibility == nil || member.kind == .literal
            ? label : label.prefix(1) + " " + label.dropFirst()
          let large =
            style == nil
            && measure(String(spaced), 15, italic: member.abstractOperation) + 28 <= rect.width
          shapes.append(
            .text(
              large ? String(spaced) : label, CGPoint(x: rect.minX + 14, y: baseline + 16),
              size: large ? 15 : 14,
              ink: style?.text
                ?? (style == nil && member.kind == .operation
                  ? (palette == .dark ? "#B2B1BE" : "#656576") : palette.foreground),
              italic: member.abstractOperation,
              underlined: member.kind != .literal && member.isStatic == true))
          baseline += Compartment.rowHeight
        }
        baseline = bottom
      }
      for (item, rows) in inner {
        let h = CGFloat(rows.count + 1) * 22 + 14
        let child = CGRect(x: rect.minX + 12, y: baseline + 6, width: rect.width - 24, height: h)
        shapes.append(.box(child, fill: palette.fill, stroke: palette.accent, width: 1))
        shapes.append(
          .text(
            item.name, CGPoint(x: child.minX + 10, y: child.minY + 21),
            bold: true, ink: palette.foreground, italic: item.kind == .abstract))
        for (i, member) in rows.enumerated() {
          let y = child.minY + 43 + CGFloat(i) * 22
          if member.kind == .literal && (i == 0 || rows[i - 1].kind != .literal) {
            shapes.append(
              .path(
                [CGPoint(x: child.minX, y: y - 16), CGPoint(x: child.maxX, y: y - 16)],
                stroke: palette.accent, width: 1))
          }
          shapes.append(
            .text(
              project.diagramLabel(member), CGPoint(x: child.minX + 10, y: y),
              ink: palette.foreground, italic: member.abstractOperation,
              underlined: member.kind != .literal && member.isStatic == true))
        }
        baseline += h + 16
      }
    }
    let base = self
    let conflicts = drawRelations(diagram, project, proxies, move: move)
    if move == nil, !conflicts.isEmpty && diagram.relations.count <= 100 {
      // Give constrained connectors first choice of corridors on the second pass.
      var retry = base
      var alternate = diagram
      alternate.relations =
        diagram.relations.filter(conflicts.contains)
        + diagram.relations.filter { !conflicts.contains($0) }
      _ = retry.drawRelations(alternate, project, proxies)
      if retry.intersections < intersections
        && retry.warnings.count - retry.routeWarnings <= warnings.count - routeWarnings
      {
        self = retry
      }
    }
    return boxes
  }

  private var routeWarnings: Int { warnings.filter { $0.hasPrefix("Route intersection:") }.count }

  // Keep the existing frame and compartment boundaries for hit testing and routing.
  private mutating func classCard(
    _ item: Classifier, color: ClassHeader, rect: CGRect, header: CGFloat, border: String,
    titleCenter: CGFloat, roomy: Bool
  ) {
    let dark = palette == .dark
    let tint = color.tint(dark: dark)
    let badge = dark && color == .violet ? palette.accent : color.rawValue
    let letter =
      switch item.kind {
      case .class: "C"
      case .abstract: "A"
      case .interface: "I"
      case .enumeration: "E"
      }
    let top = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: header)
    shapes.append(.box(rect, fill: palette.surface, stroke: border, width: 1, radius: 10))
    shapes.append(.box(top, fill: tint, stroke: tint, width: 0, radius: 10))
    if header < rect.height {
      shapes.append(
        .box(
          CGRect(x: top.minX, y: top.maxY - 10, width: top.width, height: 10),
          fill: tint, stroke: tint, width: 0, radius: 0))
    }
    shapes.append(.box(rect, fill: nil, stroke: border, width: 1.25, radius: 10))
    let side: CGFloat = roomy ? 22 : 18
    let icon = CGRect(
      x: rect.minX + (roomy ? 14 : 8), y: titleCenter - side / 2, width: side, height: side)
    shapes.append(.box(icon, fill: badge, stroke: badge, width: 0, radius: 5))
    centered(
      letter, icon.midX, icon.midY + 4, 12, true, "#FFFFFF")
  }

  private mutating func drawRelations(
    _ diagram: Diagram, _ project: Project, _ proxies: [UUID: UUID], move: CanvasMove? = nil
  ) -> Set<UUID> {
    var conflicts = Set<UUID>()
    var lines: [CGRect] = []
    var labels: [CGRect] = []
    if diagram.nesting == .linked {
      for node in diagram.nodes {
        guard let parent = project.classes[node.elementId]?.enclosingClassId,
          let a = frames[parent], let b = frames[node.elementId]
        else { continue }
        let path = connector(a, b, [], node.elementId, lines)
        lines += segments(path)
        shapes.append(.path(path, stroke: palette.foreground, width: 1.5))
        let p = path[0]
        shapes.append(
          .ellipse(
            CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14), palette.fill, palette.foreground,
            1.5))
        centered("+", p.x, p.y + 5, 16, true, palette.foreground)
      }
    }
    for id in diagram.relations {
      guard let edge = project.relations[id] else { continue }
      let source = proxies[edge.from] ?? edge.from
      let target = proxies[edge.to] ?? edge.to
      guard source != target || (source == edge.from && target == edge.to), let a = frames[source],
        let b = frames[target]
      else { continue }
      let route =
        source != edge.from || target != edge.to
        ? nil : diagram.routes?.first { $0.relationId == id }
      let edgeStyle =
        route?.resolved(project)
        ?? (edge.kind == .association
          ? Style(
            stroke: palette == .dark ? "#9B9BA8" : "#77798B",
            text: palette == .dark ? "#B2B1BE" : "#656576") : nil)
      let cached = route?.points.isEmpty != false ? move?.path(id, from: source, to: target) : nil
      // Anchored paths use their own constrained search, or the stationary path during a drag.
      let pinned =
        (route?.source != nil || route?.target != nil) && route?.points.isEmpty == true && a != b
      let fallback =
        cached ?? (pinned ? [] : connector(a, b, route?.points ?? [], id, lines, labels))
      let geometry = ArrowGeometry(
        a, b, route: route, style: edgeStyle, fallback: fallback, lane: lane(edge.from, edge.to),
        obstacles: pinned && cached == nil ? Array(frames.values) : [])
      vertices[id] = geometry.vertices
      let points = geometry.path
      let segments = segments(points)
      if move == nil {
        let count = segments.reduce(0) { total, r in total + lines.filter { crosses(r, $0) }.count }
        intersections += count
        if count > 0 {
          conflicts.insert(id)
          warnings.append("Route intersection: \(id)")
        }
        if segments.contains(where: { part in labels.contains(where: part.intersects) }) {
          warnings.append("Route crosses label: \(id)")
        }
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
          var positions = [
            CGPoint(x: tx, y: ty), CGPoint(x: tx, y: p.y + 22), CGPoint(x: tx, y: p.y - 28),
            CGPoint(x: tx, y: p.y + 40),
          ]
          if p.x == q.x {
            positions += positions.map { CGPoint(x: p.x - measure(text, 12) - 8, y: $0.y) }
          } else {
            let x = tx + (q.x < p.x ? -20 : 20)
            positions += [CGPoint(x: x, y: p.y - 10), CGPoint(x: x, y: p.y + 24)]
          }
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
    return conflicts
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
    _ a: CGRect, _ b: CGRect, _ via: [Route.Point], _ id: UUID, _ previous: [CGRect],
    _ labels: [CGRect] = []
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
        if labels.contains(where: part.intersects) { score += 3000 }
        score += part.width + part.height
        for existing in previous where existing.intersects(part) {
          let overlap = part.intersection(existing)
          if max(overlap.width, overlap.height) > 6 {
            score += 450
          } else if crosses(part, existing) {
            score += 2400
          }
        }
        if score >= best { break }
      }
      if score < best {
        best = score
        winner = path
      }
    }
    let shortest =
      max(0, abs(a.midX - b.midX) - (a.width + b.width) / 2)
      + max(0, abs(a.midY - b.midY) - (a.height + b.height) / 2)
    if best > shortest + 180,
      let path = OrthogonalSearch(
        obstacles: Array(frames.values), existing: previous, labels: labels
      ).path(from: a, to: b, limit: best)
    {
      return path
    }
    if let winner { return winner }
    warnings.append("Route crosses an obstacle: \(id)")
    return candidates[0]
  }
}
