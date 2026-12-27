import Foundation

extension Container {
  var tabWidth: CGFloat { measure(name, 15, true) + 36 }

  package func packageTab(in frame: CGRect) -> [CGPoint] {
    let x = frame.minX
    let y = frame.minY
    return ArrowGeometry.rounded(
      [
        CGPoint(x: x, y: y + 28), CGPoint(x: x, y: y),
        CGPoint(x: x + tabWidth, y: y), CGPoint(x: x + tabWidth, y: y + 28),
      ], 7)
  }
}

extension Scene {
  func freeOrigin(_ rect: CGRect, inside box: Container) -> CGPoint {
    var r = rect
    r.origin = CGPoint(x: box.x + 32, y: box.y + 60)
    while let other = frames.values.first(where: { $0.insetBy(dx: -42, dy: -42).intersects(r) }) {
      r.origin.y = other.maxY + 56
    }
    return r.origin
  }

  mutating func backgrounds(_ diagram: Diagram, _ project: Project, frozen: [UUID: CGRect]? = nil) {
    var background: [Shape] = []
    let hidden = diagram.projection(project)
    let visible = diagram.orderedContainers.filter {
      hidden[$0.id] == nil || hidden[$0.id] == $0.id
    }
    for group in visible.reversed() {
      if let frame = frozen?[group.id] {
        containerFrames[group.id] = frame
        continue
      }
      var r = group.rect
      for child in visible where child.parentId == group.id {
        if let bounds = containerFrames[child.id] { r = r.union(bounds.insetBy(dx: -20, dy: -20)) }
      }
      for node in diagram.nodes where node.container == group.id {
        if let frame = frames[node.elementId] {
          // A pinned class may deliberately live outside its package on this sheet.
          if diagram.type == .class, node.pinned == true,
            !group.rect.contains(CGPoint(x: frame.midX, y: frame.midY))
          {
            continue
          }
          r.size.width = max(r.width, frame.maxX + 24 - r.minX)
          r.size.height = max(r.height, frame.maxY + 24 - r.minY)
        }
      }
      r.size.width = max(group.tabWidth + 20, r.width)
      containerFrames[group.id] = group.collapsed == true ? group.foldedFrame : r
    }
    for group in visible {
      guard let r = containerFrames[group.id] else { continue }
      let style = palette.readable(group.resolved(project))
      let stroke = style?.stroke ?? palette.accent
      let width = style?.lineWidth ?? 1.5
      let x = r.minX
      let y = r.minY
      if diagram.type == .class {
        let dark = palette.isDark
        let border = style?.stroke ?? palette.colors?.wire ?? (dark ? "#666A78" : "#B9C1D0")
        let top = CGPoint(x: x, y: y + 28)
        let outline = ArrowGeometry.rounded(
          [
            top, CGPoint(x: r.maxX, y: top.y), CGPoint(x: r.maxX, y: r.maxY),
            CGPoint(x: x, y: r.maxY), top,
          ], 10)
        background.append(.path(outline, stroke: border, width: style?.lineWidth ?? 1.25))
        background.append(
          .path(
            group.packageTab(in: r), stroke: border,
            fill: style?.fill ?? palette.headerTint(.blue), width: style?.lineWidth ?? 1.25)
        )
      } else {
        background.append(
          .box(r, fill: style?.fill ?? palette.container, stroke: stroke, width: width, radius: 0))
        if diagram.type == .activity {
          background.append(
            .path(
              [CGPoint(x: x, y: y + 28), CGPoint(x: r.maxX, y: y + 28)],
              stroke: stroke, width: width))
        }
      }
      if group.collapsed == true {
        background.append(
          .text("[+]", CGPoint(x: x + 12, y: y + 50), ink: style?.stroke ?? palette.foreground))
      }
      background.append(
        .text(
          group.name,
          CGPoint(
            x: diagram.type == .activity ? r.midX - measure(group.name, 15, true) / 2 : x + 18,
            y: y + 20), size: 15, bold: true,
          ink: style?.text ?? (diagram.type == .class ? palette.foreground : palette.accent)))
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
      let nameCount = lines.count
      if let points = item.points, !points.isEmpty { lines += ["Extension points"] + points }
      let w =
        (lines.enumerated().map { index, text in
          measure(text, 15, true, italic: index < nameCount && item.abstract == true)
        }.max() ?? 0) + 32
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
      let style = palette.readable(node.resolved(project))
      let stroke = style?.stroke ?? palette.accent
      let fill = style?.fill ?? palette.fill
      let x = r.midX
      let y = r.minY
      var baseline = r.midY - h / 2 + 15
      if item.actor && item.rectangle != true {
        shapes.append(
          .ellipse(
            CGRect(x: x - 11, y: y, width: 22, height: 22), fill, stroke, style?.lineWidth ?? 1.5))
        for path in [
          [CGPoint(x: x, y: y + 22), CGPoint(x: x, y: y + 48)],
          [CGPoint(x: x - 22, y: y + 32), CGPoint(x: x + 22, y: y + 32)],
          [CGPoint(x: x - 18, y: y + 70), CGPoint(x: x, y: y + 48), CGPoint(x: x + 18, y: y + 70)],
        ] { shapes.append(.path(path, stroke: stroke, width: style?.lineWidth ?? 2)) }
        baseline = y + 90
      } else if item.actor {
        shapes.append(
          .box(r, fill: fill, stroke: stroke, width: style?.lineWidth ?? 1.5, radius: 0))
        centered("«actor»", x, y + 30)
        baseline += 12
      } else {
        shapes.append(.ellipse(r, fill, stroke, style?.lineWidth ?? 1.5))
      }
      for (index, line) in lines.enumerated() {
        if index == nameCount && item.points?.isEmpty == false {
          shapes.append(
            .path(
              [
                CGPoint(x: x - r.width * 0.39, y: baseline - 15),
                CGPoint(x: x + r.width * 0.39, y: baseline - 15),
              ], stroke: stroke, width: 1))
          centered(line, x, baseline, 12, false, stroke)
        } else {
          centered(
            line, x, baseline, 15, true, style?.text,
            italic: index < nameCount && item.abstract == true)
        }
        baseline += 20
      }
    }
    subjectLinks(diagram, project)
  }

  mutating func subjectLinks(_ diagram: Diagram, _ project: Project) {
    for id in diagram.relations {
      guard let edge = project.links[id], let a = frames[edge.from], let b = frames[edge.to] else {
        continue
      }
      let source = project.connectionFrame(a, for: edge.from)
      let target = project.connectionFrame(b, for: edge.to)
      var route = diagram.routes?.first { $0.relationId == id }
      if edge.kind == .controlFlow {
        func barAnchor(_ id: UUID, _ rect: CGRect, _ other: CGRect) -> Anchor? {
          guard let kind = project.subjects[id]?.activity, kind == .fork || kind == .join,
            abs(rect.midY - other.midY) > rect.height
          else { return nil }
          let fraction = (other.midX - rect.minX) / rect.width
          return Anchor(other.midY < rect.midY ? .top : .bottom, min(0.9, max(0.1, fraction)))
        }
        var flow = diagram.route(id)
        flow.source = flow.source ?? barAnchor(edge.from, source, target)
        flow.target = flow.target ?? barAnchor(edge.to, target, source)
        route = flow
      }
      let linkStyle = route?.resolved(project)
      let geometry = ArrowGeometry(
        source, target, route: route, style: linkStyle, fallback: [], useCase: true,
        ellipses: (
          project.subjects[edge.from]?.ellipse == true, project.subjects[edge.to]?.ellipse == true
        ),
        diamonds: (
          project.subjects[edge.from]?.diamond == true, project.subjects[edge.to]?.diamond == true
        ), lane: lane(edge.from, edge.to))
      vertices[id] = geometry.vertices
      let first = shapes.count
      arrow(
        geometry.path,
        edge.kind == .controlFlow
          ? .directedAssociation
          : edge.kind == .association
            ? .association : edge.kind == .generalization ? .generalization : .dependency, id: id,
        style: linkStyle, crossings: diagram.crossings ?? .normal)
      var label = route?.label?.title ?? ""
      if edge.kind == .controlFlow, let condition = edge.condition, !condition.isEmpty {
        label += (label.isEmpty ? "" : " ") + "[" + condition + "]"
      }
      if [.extend, .include].contains(edge.kind) {
        label = "«" + edge.kind.rawValue + "»" + (label.isEmpty ? "" : " " + label)
      }
      caption(label, id: id, options: route?.label, color: linkStyle?.text ?? palette.accent)
      if let details = edge.extensionNote {
        extensionNote(details, path: geometry.path, label: labelFrames[id])
      }
      relationShapes.append((id, Array(shapes[first...])))
    }
  }

  private mutating func extensionNote(_ text: String, path: [CGPoint], label: CGRect?) {
    guard
      let (a, b) = zip(path, path.dropFirst()).max(by: { $0.0.distance($0.1) < $1.0.distance($1.1) }
      )
    else { return }
    let mid = a.blend(b, 0.5)
    let alternative = a.blend(b, 0.25)
    let anchor = label?.insetBy(dx: -4, dy: -4).contains(mid) == true ? alternative : mid
    let lines = NoteLines(text)
    let horizontal = abs(a.x - b.x) >= abs(a.y - b.y)
    var rect = CGRect(
      x: horizontal ? mid.x - lines.width / 2 : anchor.x + 30,
      y: horizontal ? max(anchor.y, label?.maxY ?? anchor.y) + 22 : anchor.y + 22,
      width: lines.width, height: 36 + lines.extraHeight)
    let obstacles = shapes.map(\.frame)
    let shift: [CGFloat] = [0, 16, -16, 32, -32]
    var positions = [rect]
    if horizontal {
      var above = rect
      above.origin.y = min(anchor.y, label?.minY ?? anchor.y) - 22 - rect.height
      positions = [above, above.offsetBy(dx: 0, dy: -36), rect]
    }
    if let available = positions.flatMap({ position in
      shift.map { position.offsetBy(dx: $0, dy: 0) }
    }).first(where: { candidate in
      !obstacles.contains { $0.insetBy(dx: -4, dy: -4).intersects(candidate) }
    }) {
      rect = available
    }
    while let hit = obstacles.first(where: { $0.insetBy(dx: -4, dy: -4).intersects(rect) }) {
      rect.origin.y = hit.maxY + 12
    }
    shapes.append(
      .path(
        [
          anchor,
          CGPoint(
            x: max(rect.minX + 8, min(rect.maxX - 10, anchor.x)),
            y: rect.midY < anchor.y ? rect.maxY : rect.minY),
        ],
        dash: true, stroke: palette.noteStroke, width: 1))
    shapes += lines.shapes(in: rect, fill: palette.noteFill, stroke: palette.noteStroke, width: 1)
    lines.draw(in: &self, x: rect.midX, baseline: rect.minY + 22, color: nil)
  }
}

extension Project {
  package func connectionFrame(_ frame: CGRect, for id: UUID) -> CGRect {
    guard let item = subjects[id], item.actor, item.rectangle != true else { return frame }
    return CGRect(x: frame.midX - 22, y: frame.minY, width: 44, height: 70)
  }
}
