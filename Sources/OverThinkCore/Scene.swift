import CoreGraphics
import CoreText
import Foundation

let ink = "#19171E"
extension Preview {
  public enum Palette {
    case document, editor

    var foreground: String { ink }
    var accent: String { "#6E24CC" }
    package var fill: String { "#F1EAFE" }
    var noteFill: String { "#FFF2B0" }
    var noteStroke: String { "#C6A341" }
    var activation: String { "#E4D3FA" }
    var lifeline: String { "#827C8B" }
  }
}

func lineFor(_ value: String, _ size: Double, _ bold: Bool) -> CTLine {
  let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
  return CTLineCreateWithAttributedString(
    NSAttributedString(
      string: value,
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
      ]))
}

func measure(_ value: String, _ size: Double = 14, _ bold: Bool = false) -> Double {
  ceil(CTLineGetTypographicBounds(lineFor(value, size, bold), nil, nil, nil))
}

private func color(_ hex: String) -> CGColor {
  let rgb = Int(hex.dropFirst(), radix: 16) ?? 0
  return CGColor(
    red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
    blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

enum Shape {
  case ellipse(CGRect, String, String)
  case box(
    CGRect, fill: String? = "#FFFFFF", stroke: String = ink, width: Double = 1.5, radius: Double = 6
  )
  case path(
    [CGPoint], dash: Bool = false, stroke: String = ink, fill: String? = nil, width: Double = 1.5)
  case text(String, CGPoint, size: Double = 14, bold: Bool = false, ink: String = ink)

  var frame: CGRect {
    switch self {
    case .ellipse(let r, _, _): return r
    case .box(let rect, _, _, _, _): return rect
    case .path(let points, _, _, _, _):
      return points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    case .text(let value, let p, let size, let bold, _):
      return CGRect(x: p.x, y: p.y - size, width: measure(value, size, bold), height: size * 1.3)
    }
  }

  func draw(_ c: CGContext, line: CTLine?) {
    c.saveGState()
    defer { c.restoreGState() }
    switch self {
    case .ellipse(let r, let fill, let stroke):
      c.setFillColor(color(fill))
      c.fillEllipse(in: r)
      c.setStrokeColor(color(stroke))
      c.setLineWidth(1.5)
      c.strokeEllipse(in: r)
    case .box(let r, let fill, let stroke, let width, let radius):
      c.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
      c.setStrokeColor(color(stroke))
      c.setLineWidth(width)
      if let fill { c.setFillColor(color(fill)) }
      c.drawPath(using: fill == nil ? .stroke : .fillStroke)
    case .path(let points, let dash, let stroke, let fill, let width):
      c.addLines(between: points)
      c.setStrokeColor(color(stroke))
      c.setLineWidth(width)
      if dash { c.setLineDash(phase: 0, lengths: [6, 4]) }
      if let fill {
        c.closePath()
        c.setFillColor(color(fill))
      }
      c.drawPath(using: fill == nil ? .stroke : .fillStroke)
    case .text(let value, let p, let size, let bold, let hex):
      c.setFillColor(color(hex))
      c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      c.textPosition = p
      CTLineDraw(line ?? lineFor(value, size, bold), c)
    }
  }
  var svg: String {
    switch self {
    case .ellipse(let r, let fill, let stroke):
      return
        #"<ellipse cx="\#(r.midX)" cy="\#(r.midY)" rx="\#(r.width/2)" ry="\#(r.height/2)" fill="\#(fill)" stroke="\#(stroke)" stroke-width="1.5"/>"#
    case .box(let r, let fill, let stroke, let width, let radius):
      return
        #"<rect x="\#(r.minX)" y="\#(r.minY)" width="\#(r.width)" height="\#(r.height)" rx="\#(radius)" fill="\#(fill ?? "none")" stroke="\#(stroke)" stroke-width="\#(width)"/>"#
    case .path(let points, let dash, let stroke, let fill, let width):
      let coords = points.map { "\($0.x),\($0.y)" }.joined(separator: " ")
      let tag = fill == nil ? "polyline" : "polygon"
      return
        #"<\#(tag) points="\#(coords)" stroke="\#(stroke)" stroke-width="\#(width)" stroke-dasharray="\#(dash ? "6 4" : "none")" fill="\#(fill ?? "none")"/>"#
    case .text(let value, let p, let size, let bold, let hex):
      let escaped = value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(
        of: "<", with: "&lt;"
      ).replacingOccurrences(of: ">", with: "&gt;")
      return
        #"<text x="\#(p.x)" y="\#(p.y)" font-weight="\#(bold ? 700 : 400)" font-size="\#(size)" fill="\#(hex)">\#(escaped)</text>"#
    }
  }
}

struct Scene {
  var palette: Preview.Palette = .document
  var shapes: [Shape] = []
  var compartments: [UUID: [Compartment]] = [:]
  var containerFrames: [UUID: CGRect] = [:]
  var noteFrames: [UUID: CGRect] = [:]
  var relationShapes: [(id: UUID, shapes: [Shape])] = []
  var messageFrames: [UUID: CGRect] = [:]
  var frames: [UUID: CGRect] = [:]
  var warnings: [String] = []

  mutating func centered(
    _ value: String, _ x: Double, _ y: Double, _ size: Double = 14, _ bold: Bool = false,
    _ color: String? = nil
  ) {
    shapes.append(
      .text(
        value, CGPoint(x: x - measure(value, size, bold) / 2, y: y), size: size, bold: bold,
        ink: color ?? palette.foreground))
  }

  mutating func arrow(
    _ points: [CGPoint], _ kind: Relation.Kind, style: Style? = nil, solid: Bool = false
  ) {
    let stroke = style?.stroke ?? palette.foreground
    let width = style?.lineWidth ?? 1.5
    shapes.append(
      .path(points, dash: kind == .dependency || kind == .realization, stroke: stroke, width: width)
    )
    guard kind != .association, points.count >= 2 else { return }
    let diamond = kind == .aggregation || kind == .composition
    let path = diamond ? Array(points.reversed()) : points
    let tip = path[path.count - 1]
    let base = path[path.count - 2]
    let angle = atan2(tip.y - base.y, tip.x - base.x)
    func p(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(
        x: tip.x - x * cos(angle) - y * sin(angle), y: tip.y - x * sin(angle) + y * cos(angle))
    }
    var head = [p(12, -6), tip, p(12, 6)]
    if diamond { head.append(p(24, 0)) }
    let open = kind == .dependency || kind == .directedAssociation
    shapes.append(
      .path(
        head, stroke: stroke,
        fill: solid ? stroke : (open ? nil : (kind == .composition ? stroke : "#FFFFFF")),
        width: width))
  }
}

extension Project {
  func typeName(_ type: ValueType?) -> String {
    type?.text ?? type?.classId.flatMap { classes[$0]?.name } ?? ""
  }
  package func signature(_ member: Member) -> String {
    var text = (member.visibility?.rawValue ?? "") + member.name
    if member.kind == .operation {
      text +=
        "("
        + (member.parameters ?? []).map { parameter in
          parameter.name + (parameter.type == nil ? "" : ": " + typeName(parameter.type))
            + (parameter.defaultValue.map { " = " + $0 } ?? "")
        }.joined(separator: ", ") + ")"
    }
    if member.type != nil { text += ": " + typeName(member.type) }
    if let value = member.defaultValue { text += " = " + value }
    if member.isStatic == true { text += " {static}" }
    if member.isAbstract == true { text += " {abstract}" }
    return text
  }
  func participantName(_ p: SequenceDiagram.Participant) -> String {
    p.name ?? p.classId.flatMap { classes[$0]?.name } ?? ""
  }
  func message(_ event: SequenceDiagram.Event) -> String {
    if let id = event.operationId {
      for item in document.model.classes {
        if let m = item.members?.first(where: { $0.id == id }) {
          return m.name + "()" + (event.text.map { " · " + $0 } ?? "")
        }
      }
    }
    return event.text ?? ""
  }
}
