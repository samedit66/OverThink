import Foundation

package enum ArrowHandle: Equatable {
  case endpoint(Bool)
  case vertex(Int)
  case segment(Int)
  case insertBend(Int)
  case removeBend(Int)
  case label
}

extension Preview {
  package func arrowHandle(_ id: UUID, at p: CGPoint, tolerance: Double, zoom: Double? = nil)
    -> ArrowHandle?
  {
    if let frame = labelFrame(id), frame.contains(p) { return .label }
    guard let points = handles(id), points.count >= 2 else { return nil }
    if points[0].distance(p) <= tolerance { return .endpoint(true) }
    if points[points.count - 1].distance(p) <= tolerance { return .endpoint(false) }
    for index in 1..<(points.count - 1) where points[index].distance(p) <= tolerance {
      return .vertex(index)
    }
    if let zoom {
      for (i, center) in bendMarkers(id, zoom: zoom) where center.distance(p) <= tolerance {
        return .insertBend(i)
      }
    }
    return nil
  }

  package func bendMarkers(_ id: UUID, zoom: Double) -> [(Int, CGPoint)] {
    guard zoom > 0, let points = handles(id) else { return [] }
    let caption = labelFrame(id)?.insetBy(dx: -8 / zoom, dy: -8 / zoom)
    return zip(points, points.dropFirst()).enumerated().compactMap { i, pair in
      let (a, b) = pair
      let length = a.distance(b) * zoom
      // Leave the caption available for dragging, even on a single straight segment.
      for t in [0.5, 0.25, 0.75] where min(t, 1 - t) * length > 18 {
        let marker = a.blend(b, t)
        if caption?.contains(marker) != true { return (i, marker) }
      }
      return nil
    }
  }

  package func nearestSegment(_ id: UUID, at p: CGPoint) -> Int? {
    handles(id).flatMap { projection(p, onto: $0)?.segment }
  }

  // Captions follow the rendered path, including sampled curves and rounded corners.
  package func labelPosition(_ id: UUID, at p: CGPoint) -> Double? {
    connectionPoints(id).flatMap { projection(p, onto: $0)?.fraction }
  }

  private func projection(_ p: CGPoint, onto points: [CGPoint]) -> (segment: Int, fraction: Double)?
  {
    var length = 0.0
    var best = Double.infinity
    var segment = 0
    var along = 0.0
    for (i, pair) in zip(points, points.dropFirst()).enumerated() {
      let (a, b) = pair
      let span = a.distance(b)
      guard span > 0 else { continue }
      let dot = (p.x - a.x) * (b.x - a.x) + (p.y - a.y) * (b.y - a.y)
      let t = min(1, max(0, dot / (span * span)))
      let distance = a.blend(b, t).distance(p)
      if distance < best {
        best = distance
        segment = i
        along = length + span * t
      }
      length += span
    }
    return length > 0 ? (segment, min(1, along / length)) : nil
  }
}

extension Project {
  package func captioning(_ id: UUID, in diagram: UUID, title: String, position: Double? = nil)
    throws -> Project
  {
    let text = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : title
    return try changingLabel(id, in: diagram) { label in
      if (label.title ?? "").isEmpty, text != nil, let position {
        label.position = position
        label.dx = nil
        label.dy = nil
      }
      label.title = text
    }
  }

  package func editArrow(
    _ id: UUID, in diagram: Diagram, preview: Preview, handle: ArrowHandle, start: CGPoint,
    point: CGPoint
  ) throws -> Project {
    guard let pair = endpoints(id, in: diagram) else { throw ProjectError("Unknown relation") }
    let dx = point.x - start.x
    let dy = point.y - start.y
    if handle == .label {
      return try changingLabel(id, in: diagram.id) { label in
        label.dx = (label.dx ?? 0) + dx
        label.dy = (label.dy ?? 0) + dy
      }
    }
    guard var path = preview.handles(id), path.count >= 2 else {
      throw ProjectError("Missing route")
    }
    let route = diagram.route(id)
    let mode = route.routing ?? route.resolved(self)?.arrow?.routing ?? .auto
    var manual: Routing = .polyline
    switch handle {
    case .label: return self
    case .endpoint(let source):
      let previous = source ? pair.0 : pair.1
      guard
        let target = preview.frames.first(where: { $0.value.contains(point) })?.key
          ?? preview.frames.first(where: { $0.value.insetBy(dx: -10, dy: -10).contains(point) })?
          .key,
        let rect = preview.frames[target]
      else { throw ProjectError("Drop on an element") }
      let project =
        target == previous
        ? self
        : try reconnecting(
          id, in: diagram.id, from: source ? target : pair.0, to: source ? pair.1 : target)
      return try project.changingRoute(id, in: diagram.id) { next in
        let pin = Anchor.nearest(point, in: rect)
        if source { next.source = pin } else { next.target = pin }
      }
    case .vertex(let i), .removeBend(let i):
      guard i > 0, i < path.count - 1 else { throw ProjectError("Invalid vertex") }
      if case .removeBend = handle {
        path.remove(at: i)
      } else {
        path[i] = point
        if mode == .bezier { manual = .bezier }
      }
    case .segment(let i), .insertBend(let i):
      guard i >= 0, i < path.count - 1 else { throw ProjectError("Invalid segment") }
      if case .insertBend = handle {
        path.insert(point, at: i + 1)
      } else {
        let a = path[i]
        let b = path[i + 1]
        let normal = CGPoint(x: a.y - b.y, y: b.x - a.x)
        let scale =
          (normal.x * dx + normal.y * dy) / max(0.001, normal.x * normal.x + normal.y * normal.y)
        func moved(_ p: CGPoint) -> CGPoint {
          CGPoint(x: p.x + normal.x * scale, y: p.y + normal.y * scale)
        }
        path[i + 1] = moved(i + 1 == path.count - 1 ? a.blend(b, 0.8) : b)
        path[i] = moved(i == 0 ? a.blend(b, 0.2) : a)
        if i + 1 == path.count - 1 { path.append(b) }
        if i == 0 { path.insert(a, at: 0) }
        if mode == .rounded || mode == .orthogonal || (mode == .auto && diagram.type == .class) {
          manual = mode == .orthogonal ? .orthogonal : .rounded
        }
      }
    }
    return try changingRoute(id, in: diagram.id) { next in
      next.routing = manual
      next.points = path.dropFirst().dropLast().map { Route.Point(x: $0.x, y: $0.y) }
      if let a = preview.frames[pair.0], let b = preview.frames[pair.1] {
        next.source = route.source ?? Anchor.nearest(path[0], in: a)
        next.target = route.target ?? Anchor.nearest(path[path.count - 1], in: b)
      }
    }
  }
}
