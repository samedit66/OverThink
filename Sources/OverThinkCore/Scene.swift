import CoreGraphics
import CoreText
import Foundation

let ink = "#19171E"
extension Preview {
  public enum Palette {
    case document, editor, dark, icedOut, starStruck, blood
    var surface: String { colors?.surface ?? (isDark ? "#2C2C2E" : "#FFFFFF") }
    var background: String { colors?.background ?? (isDark ? "#1C1C1E" : "#FFFFFF") }
    var container: String { colors?.paper ?? (isDark ? "#242328" : "#FAF8FF") }

    func readable(_ style: Style?) -> Style? {
      guard isDark, var style, style.text == nil, let fill = style.fill,
        let rgb = Int(fill.dropFirst(), radix: 16)
      else { return style }
      let brightness = (rgb >> 16) * 299 + ((rgb >> 8) & 255) * 587 + (rgb & 255) * 114
      if brightness > 145000 { style.text = ink }
      return style
    }

    var foreground: String { colors?.foreground ?? (isDark ? "#F2F2F7" : ink) }
    var accent: String { colors?.accent ?? (isDark ? "#BF8CFF" : "#6E24CC") }
    package var fill: String {
      colors != nil ? headerTint(.violet) : isDark ? "#403052" : "#F1EAFE"
    }
    var noteFill: String { isDark ? "#493D1C" : "#FFF2B0" }
    var noteStroke: String { isDark ? "#E7C466" : "#C6A341" }
    var lifeline: String { colors?.wire ?? (isDark ? "#AAA3B4" : "#827C8B") }
  }
}

func lineFor(_ value: String, _ size: Double, _ bold: Bool, italic: Bool = false) -> CTLine {
  let name =
    italic
    ? (bold ? "Helvetica-BoldOblique" : "Helvetica-Oblique")
    : (bold ? "Helvetica-Bold" : "Helvetica")
  let font = CTFontCreateWithName(name as CFString, size, nil)
  return CTLineCreateWithAttributedString(
    NSAttributedString(
      string: value,
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
      ]))
}

func measure(_ value: String, _ size: Double = 14, _ bold: Bool = false, italic: Bool = false)
  -> Double
{
  ceil(CTLineGetTypographicBounds(lineFor(value, size, bold, italic: italic), nil, nil, nil))
}

struct NoteLines {
  private let lines: [String]
  private let lineHeight = 18.0
  let width: Double
  var extraHeight: Double { Double(lines.count - 1) * lineHeight }

  init(_ text: String) {
    lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(
      String.init)
    width = (lines.map { measure($0) }.max() ?? 0) + 28
  }

  func draw(in scene: inout Scene, x: Double, baseline: Double, color: String?) {
    for (index, line) in lines.enumerated() where !line.isEmpty {
      scene.centered(line, x, baseline + Double(index) * lineHeight, 14, false, color)
    }
  }

  func shapes(in rect: CGRect, fill: String, stroke: String, width: Double) -> [Shape] {
    let a = CGPoint(x: rect.maxX - 10, y: rect.minY)
    let b = CGPoint(x: rect.maxX, y: rect.minY + 10)
    return [
      .path(
        [
          CGPoint(x: rect.minX, y: rect.minY), a, b,
          CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
        ], stroke: stroke, fill: fill, width: width),
      .path([a, CGPoint(x: a.x, y: b.y), b], stroke: stroke, width: width),
    ]
  }
}

private func color(_ hex: String) -> CGColor {
  let rgb = Int(hex.dropFirst(), radix: 16) ?? 0
  return CGColor(
    red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
    blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

enum Shape {
  case ellipse(CGRect, String, String, Double)
  case box(
    CGRect, fill: String? = "#FFFFFF", stroke: String = ink, width: Double = 1.5, radius: Double = 6
  )
  case path(
    [CGPoint], dash: Bool = false, stroke: String = ink, fill: String? = nil, width: Double = 1.5,
    pattern: [Double]? = nil)
  indirect case rotated(Shape, CGPoint, Double)
  case text(
    String, CGPoint, size: Double = 14, bold: Bool = false, ink: String = ink,
    italic: Bool = false, underlined: Bool = false)

  var frame: CGRect {
    switch self {
    case .ellipse(let r, _, _, _): return r
    case .box(let rect, _, _, _, _): return rect
    case .rotated(let item, let pivot, let angle):
      return item.frame.applying(
        CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: angle).translatedBy(
          x: -pivot.x, y: -pivot.y))
    case .path(let points, _, _, _, _, _):
      return points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    case .text(let value, let p, let size, let bold, _, let italic, _):
      return CGRect(
        x: p.x, y: p.y - size, width: measure(value, size, bold, italic: italic), height: size * 1.3
      )
    }
  }

  func draw(_ c: CGContext, line: CTLine?) {
    c.saveGState()
    defer { c.restoreGState() }
    switch self {
    case .ellipse(let r, let fill, let stroke, let width):
      c.setFillColor(color(fill))
      c.fillEllipse(in: r)
      c.setStrokeColor(color(stroke))
      c.setLineWidth(width)
      c.strokeEllipse(in: r)
    case .box(let r, let fill, let stroke, let width, let radius):
      c.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
      c.setStrokeColor(color(stroke))
      c.setLineWidth(width)
      if let fill { c.setFillColor(color(fill)) }
      c.drawPath(using: fill == nil ? .stroke : .fillStroke)
    case .path(let points, let dash, let stroke, let fill, let width, let pattern):
      c.addLines(between: points)
      c.setStrokeColor(color(stroke))
      c.setLineWidth(width)
      if let pattern {
        c.setLineDash(phase: 0, lengths: pattern.map { CGFloat($0) })
      } else if dash {
        c.setLineDash(phase: 0, lengths: [6, 4])
      }
      if let fill {
        c.closePath()
        c.setFillColor(color(fill))
      }
      c.drawPath(using: fill == nil ? .stroke : .fillStroke)
    case .rotated(let item, let pivot, let angle):
      c.translateBy(x: pivot.x, y: pivot.y)
      c.rotate(by: angle)
      c.translateBy(x: -pivot.x, y: -pivot.y)
      item.draw(c, line: nil)
    case .text(let value, let p, let size, let bold, let hex, let italic, let underlined):
      c.setFillColor(color(hex))
      c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      c.textPosition = p
      let text = line ?? lineFor(value, size, bold, italic: italic)
      CTLineDraw(text, c)
      if underlined {
        let y = p.y + size / 8
        c.setStrokeColor(color(hex))
        c.setLineWidth(1)
        c.addLines(between: [
          CGPoint(x: p.x, y: y),
          CGPoint(x: p.x + CTLineGetTypographicBounds(text, nil, nil, nil), y: y),
        ])
        c.strokePath()
      }
    }
  }
  var svg: String {
    switch self {
    case .ellipse(let r, let fill, let stroke, let width):
      return
        #"<ellipse cx="\#(r.midX)" cy="\#(r.midY)" rx="\#(r.width/2)" ry="\#(r.height/2)" fill="\#(fill)" stroke="\#(stroke)" stroke-width="\#(width)"/>"#
    case .box(let r, let fill, let stroke, let width, let radius):
      return
        #"<rect x="\#(r.minX)" y="\#(r.minY)" width="\#(r.width)" height="\#(r.height)" rx="\#(radius)" fill="\#(fill ?? "none")" stroke="\#(stroke)" stroke-width="\#(width)"/>"#
    case .path(let points, let dash, let stroke, let fill, let width, let pattern):
      let dashText = pattern?.map { String($0) }.joined(separator: " ") ?? (dash ? "6 4" : "none")
      let coords = points.map { "\($0.x),\($0.y)" }.joined(separator: " ")
      let tag = fill == nil ? "polyline" : "polygon"
      return
        #"<\#(tag) points="\#(coords)" stroke="\#(stroke)" stroke-width="\#(width)" stroke-dasharray="\#(dashText)" fill="\#(fill ?? "none")"/>"#
    case .rotated(let item, let pivot, let angle):
      return
        #"<g transform="rotate(\#(angle*180/Double.pi) \#(pivot.x) \#(pivot.y))">\#(item.svg)</g>"#
    case .text(let value, let p, let size, let bold, let hex, let italic, let underlined):
      let escaped = value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(
        of: "<", with: "&lt;"
      ).replacingOccurrences(of: ">", with: "&gt;")
      return
        #"<text x="\#(p.x)" y="\#(p.y)" font-weight="\#(bold ? 700 : 400)" font-size="\#(size)" fill="\#(hex)"\#(italic ? #" font-style="italic""# : "")\#(underlined ? #" text-decoration="underline""# : "")>\#(escaped)</text>"#
    }
  }
}

struct Scene {
  var palette: Preview.Palette = .document
  var shapes: [Shape] = []
  var classTitles: [UUID: CGRect] = [:]
  var compartments: [UUID: [Compartment]] = [:]
  var containerFrames: [UUID: CGRect] = [:]
  var noteFrames: [UUID: CGRect] = [:]
  var arrowPaths: [UUID: [CGPoint]] = [:]
  var vertices: [UUID: [CGPoint]] = [:]
  var labelFrames: [UUID: CGRect] = [:]
  var lanes: [Set<UUID>: Int] = [:]
  var relationShapes: [(id: UUID, shapes: [Shape])] = []
  var activations: [Activation] = []
  var messageSlots: [(until: CGFloat, destination: EventDestination)] = []
  var lifelineEnds: [UUID: CGFloat] = [:]
  var messageFrames: [UUID: CGRect] = [:]
  var frames: [UUID: CGRect] = [:]
  var intersections = 0
  var warnings: [String] = []

  mutating func centered(
    _ value: String, _ x: Double, _ y: Double, _ size: Double = 14, _ bold: Bool = false,
    _ color: String? = nil, italic: Bool = false
  ) {
    shapes.append(
      .text(
        value, CGPoint(x: x - measure(value, size, bold, italic: italic) / 2, y: y), size: size,
        bold: bold,
        ink: color ?? palette.foreground, italic: italic))
  }

  mutating func interactionFrame(
    _ rect: CGRect, title: String, ink: String, width: Double, textColor: String? = nil
  ) {
    let x = rect.minX
    let y = rect.minY
    let tab = x + measure(title, 14, true) + 22
    shapes.append(.box(rect, fill: nil, stroke: ink, width: width, radius: 0))
    shapes.append(
      .path(
        [
          CGPoint(x: tab + 8, y: y), CGPoint(x: tab + 8, y: y + 12),
          CGPoint(x: tab, y: y + 20), CGPoint(x: x, y: y + 20),
        ], stroke: ink, width: width))
    shapes.append(.text(title, CGPoint(x: x + 8, y: y + 15), bold: true, ink: textColor ?? ink))
  }

}

extension Project {
  func typeName(_ type: ValueType?) -> String {
    type?.text ?? type?.classId.flatMap { classes[$0]?.name } ?? ""
  }
  package func signature(_ member: Member) -> String {
    memberSignature(member) + (member.isStatic == true ? " {static}" : "")
      + (member.isAbstract == true ? " {abstract}" : "")
  }

  func memberSignature(_ member: Member) -> String {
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
    return text
  }
  func diagramLabel(_ member: Member) -> String {
    member.kind == .literal ? member.name : memberSignature(member)
  }
  func participantName(_ p: SequenceDiagram.Participant) -> String {
    p.name ?? p.classId.flatMap { classes[$0]?.name } ?? ""
  }
  func lifelineLabel(_ p: SequenceDiagram.Participant) -> String {
    guard let type = p.classId.flatMap({ classes[$0]?.name }) else { return p.name ?? "" }
    return p.name.map { "\($0): \(type)" } ?? ":\(type)"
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
