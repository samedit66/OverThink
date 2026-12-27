import CoreGraphics
import Foundation

extension Scene {
  mutating func arrow(
    _ points: [CGPoint], _ kind: Relation.Kind, id: UUID, style: Style?, solid: Bool = false,
    crossings: Crossings = .normal
  ) {
    guard points.count >= 2 else { return }
    let stroke = style?.stroke ?? palette.foreground
    let lineWidth = style?.lineWidth ?? 1.5
    let spec = (style?.arrow ?? ArrowStyle()).resolved(kind, solid: solid)
    let gap = spec.spacing ?? 4
    let dash = spec.dash ?? 6
    let pattern: [Double]?
    switch spec.pattern {
    case .dotted: pattern = [max(1, lineWidth), gap]
    case .dashDot: pattern = [dash, gap, max(1, lineWidth), gap]
    case .dashed: pattern = (dash == 6 && gap == 4) ? nil : [dash, gap]
    default: pattern = nil
    }
    for path in crossingPaths(points, crossings) {
      shapes.append(
        .path(
          path, dash: spec.pattern == .dashed, stroke: stroke, width: lineWidth, pattern: pattern))
    }
    arrowPaths[id] = points
    func head(_ type: ArrowHead, _ tip: CGPoint, _ base: CGPoint) -> [Shape] {
      let angle = atan2(tip.y - base.y, tip.x - base.x)
      let l = spec.length ?? 12
      let w = (spec.width ?? 12) / 2
      let color = spec.headStroke ?? stroke
      func p(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(
          x: tip.x - x * cos(angle) - y * sin(angle), y: tip.y - x * sin(angle) + y * cos(angle))
      }
      func line(_ points: [CGPoint], _ fill: String? = nil) -> Shape {
        .path(points, stroke: color, fill: fill, width: lineWidth)
      }
      let triangle = [p(l, -w), tip, p(l, w)]
      let filled = spec.headFill ?? color
      let hollow = spec.free == true ? spec.headFill ?? palette.background : palette.background
      switch type {
      case .plain: return []
      case .open: return [line(triangle)]
      case .filled, .triangle: return [line(triangle, type == .filled ? filled : hollow)]
      case .diamond, .solidDiamond:
        return [line(triangle + [p(2 * l, 0)], type == .diamond ? hollow : filled)]
      case .circle, .dot:
        let center = p(w, 0)
        return [
          .ellipse(
            CGRect(x: center.x - w, y: center.y - w, width: 2 * w, height: 2 * w),
            type == .dot ? filled : hollow, color, lineWidth)
        ]
      case .cross: return [line([p(0, -w), p(l, w)]), line([p(l, -w), p(0, w)])]
      case .bar: return [line([p(0, -w), p(0, w)])]
      }
    }
    shapes += head(spec.start ?? .plain, points[0], points[1])
    shapes += head(spec.end ?? .plain, points[points.count - 1], points[points.count - 2])
  }

  mutating func caption(
    _ title: String, id: UUID, options: ArrowLabel?, color: String, offset: Double = 0,
    background: Bool = true
  ) {
    guard !title.isEmpty, let points = arrowPaths[id], points.count >= 2 else { return }
    let segments = zip(points, points.dropFirst())
    let length = segments.reduce(0.0) { $0 + $1.0.distance($1.1) }
    var remaining = length * (options?.position ?? 0.5)
    var center = points[0]
    var angle = 0.0
    for (a, b) in segments {
      let distance = a.distance(b)
      if remaining <= distance + 0.001 && distance > 0 {
        center = a.blend(b, remaining / distance)
        angle = atan2(b.y - a.y, b.x - a.x)
        if abs(angle) > Double.pi / 2 { angle += angle > 0 ? -Double.pi : Double.pi }
        break
      }
      remaining -= distance
    }
    let size = options?.size ?? 13
    let dy = options?.offset ?? offset
    center.x += (options?.dx ?? 0) - sin(angle) * dy
    center.y += (options?.dy ?? 0) + cos(angle) * dy
    let width = measure(title, size)
    let rect = CGRect(
      x: center.x - width / 2 - 5, y: center.y - size / 2 - 4, width: width + 10, height: size + 8)
    func oriented(_ shape: Shape) -> Shape {
      options?.aligned == true ? .rotated(shape, center, angle) : shape
    }
    let box = oriented(
      .box(rect, fill: palette.background, stroke: palette.background, width: 0, radius: 4))
    labelFrames[id] = box.frame
    if options?.background ?? background { shapes.append(box) }
    shapes.append(
      oriented(
        .text(
          title, CGPoint(x: center.x - width / 2, y: center.y + (size * 0.35).rounded()),
          size: size, ink: color)))
  }
}

extension Style {
  package func drawArrow(
    in context: CGContext, size: CGSize, kind: Relation.Kind, solid: Bool = false
  ) {
    var scene = Scene()
    let inset = min(8, size.width / 6)
    scene.arrow(
      [CGPoint(x: inset, y: size.height / 2), CGPoint(x: size.width - inset, y: size.height / 2)],
      kind, id: UUID(), style: self, solid: solid)
    for shape in scene.shapes { shape.draw(context, line: nil) }
  }
}

extension Preview {
  package func drawConnection(
    in context: CGContext, from source: UUID, to target: UUID?,
    cursor: CGPoint, route: Route, kind: Relation.Kind, zoom: Double, project: Project,
    messageY: CGFloat? = nil, activation: Activation? = nil, autoActivate: Bool = false
  ) {
    guard let frame = frames[source] else { return }
    let a = project.connectionFrame(frame, for: source)
    let b =
      target.flatMap { id in frames[id].map { project.connectionFrame($0, for: id) } }
      ?? CGRect(x: cursor.x - 0.01, y: cursor.y - 0.01, width: 0.02, height: 0.02)
    var style = route.overrides ?? Style()
    style.stroke = "#8055EB"
    style.lineWidth = 2 / zoom
    var scene = Scene()
    if let y = messageY {
      let reply = kind == .dependency
      let start = activation?.frame.midX ?? a.midX
      let parent = activation?.parent.flatMap { id in activations.first { $0.id == id } }
      let end = reply ? parent?.frame.midX ?? b.midX : b.midX
      let sign = end > start ? 1.0 : -1.0
      let x = start + (activation == nil ? 0 : 8 * sign)
      let dest = end - (target != nil && (reply ? parent != nil : autoActivate) ? 8 * sign : 0)
      guard (dest - x) * sign > 1 else { return }
      scene.arrow(
        [CGPoint(x: x, y: y), CGPoint(x: dest, y: y)], kind, id: route.relationId, style: style,
        solid: !reply)
    } else {
      let from = project.subjects[source]
      let to = target.flatMap { project.subjects[$0] }
      let geometry = ArrowGeometry(
        a, b, route: route, style: style, fallback: [], useCase: from != nil,
        ellipses: (from?.ellipse == true, to?.ellipse == true),
        diamonds: (from?.diamond == true, to?.diamond == true), obstacles: Array(frames.values))
      scene.arrow(geometry.path, kind, id: route.relationId, style: style)
    }
    for shape in scene.shapes { shape.draw(context, line: nil) }
  }
}
