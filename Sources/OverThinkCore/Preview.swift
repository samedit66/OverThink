import CoreGraphics
import CoreText
import Foundation
import ImageIO

struct Box {
  let item: Classifier
  var rect: CGRect
}

public struct Preview {
  private var scene = Scene()
  private var drawing: [(frame: CGRect, line: CTLine?)] = []
  package func classTitleFrame(_ id: UUID) -> CGRect? { scene.classTitles[id] }
  package var compartments: [UUID: [Compartment]] { scene.compartments }
  package var containerFrames: [UUID: CGRect] { scene.containerFrames }
  package var noteFrames: [UUID: CGRect] { scene.noteFrames }
  package func reanchoring(_ note: Note, to target: UUID?) -> Note {
    var result = note
    let old = note.anchorId.flatMap { frames[$0]?.origin } ?? .zero
    let new = target.flatMap { frames[$0]?.origin } ?? .zero
    let x = note.x.map { $0 + old.x } ?? noteFrames[note.id]?.minX ?? 0
    let y = note.y.map { $0 + old.y } ?? noteFrames[note.id]?.minY ?? 0
    result.anchorId = target
    result.x = x - new.x
    result.y = y - new.y
    return result
  }

  // Test the same paths, arrowheads and labels that are drawn, in front-to-back order.
  package func relations(at point: CGPoint, tolerance: CGFloat) -> [UUID] {
    scene.relationShapes.reversed().compactMap { relation in
      let hit = relation.shapes.contains { shape in
        guard case .path(let points, _, _, let fill, let width, _) = shape else {
          return shape.frame.contains(point)
        }
        let radius = width / 2 + tolerance
        guard shape.frame.insetBy(dx: -radius, dy: -radius).contains(point) else { return false }
        let path = CGMutablePath()
        path.addLines(between: points)
        if fill != nil {
          path.closeSubpath()
          if path.contains(point) { return true }
        }
        return path.copy(
          strokingWithWidth: 2 * radius, lineCap: .round,
          lineJoin: .round, miterLimit: 1
        ).contains(point)
      }
      return hit ? relation.id : nil
    }
  }

  package var connectionPaths: [UUID: [CGPoint]] { scene.arrowPaths }
  package func connectionPoints(_ id: UUID) -> [CGPoint]? {
    scene.arrowPaths[id]
  }
  package func handles(_ id: UUID) -> [CGPoint]? { scene.vertices[id] }
  package func labelFrame(_ id: UUID) -> CGRect? { scene.labelFrames[id] }

  package func messageDestination(at y: CGFloat) -> EventDestination {
    scene.messageSlots.first { $0.until > y }?.destination ?? .end
  }
  package var activations: [Activation] { scene.activations }
  package var lifelineEnds: [UUID: CGFloat] { scene.lifelineEnds }
  public var messageFrames: [UUID: CGRect] { scene.messageFrames }
  var boxes: [Box] = []
  public var intersections: Int { scene.intersections }
  public var warnings: [String] { scene.warnings }
  public var frames: [UUID: CGRect] { scene.frames }
  public private(set) var bounds = CGRect.null
  // The canvas supplies its own padding and reserves space for the floating tools.
  package private(set) var contentBounds = CGRect.null

  public init(project: Project, diagram: Diagram, margin: Double = 32, palette: Palette = .document)
    throws
  {
    try self.init(
      project: project, diagram: diagram, margin: margin, palette: palette, expansion: nil)
  }

  struct Expansion {
    let owner: UUID
    let kind: Member.Kind
    let growth: CGFloat
  }

  package func expandingSection(
    of owner: UUID, operations: Bool, by growth: CGFloat,
    project: Project, diagram: Diagram
  ) throws -> Preview {
    var fixed = diagram
    // Keep automatically placed neighbours stationary during an edit.
    for i in fixed.nodes.indices where fixed.nodes[i].x == nil {
      if let origin = frames[fixed.nodes[i].elementId]?.origin {
        fixed.nodes[i].x = origin.x
        fixed.nodes[i].y = origin.y
      }
    }
    let expansion = Expansion(
      owner: owner, kind: operations ? .operation : .attribute, growth: max(0, growth))
    return try Preview(
      project: project, diagram: fixed, margin: 32, palette: scene.palette, expansion: expansion)
  }

  var canvasPalette: Palette { scene.palette }

  init(
    project: Project, diagram: Diagram, margin: Double, palette: Palette, expansion: Expansion?,
    move: CanvasMove? = nil
  ) throws {
    scene.palette = palette
    guard margin.isFinite, margin >= 0 else { throw ProjectError("Invalid margin") }
    if let sequence = diagram.sequence {
      scene.sequence(sequence, project)
    } else {
      if diagram.type == .activity {
        scene.activities(diagram, project)
      } else if diagram.type == .useCase {
        scene.useCases(diagram, project)
      } else {
        boxes = try scene.classes(diagram, project, expansion: expansion, move: move)
      }
      scene.backgrounds(
        diagram, project, frozen: diagram.type == .class ? move?.base.containerFrames : nil)
    }
    let hidden = diagram.projection(project)
    for note in diagram.notes ?? [] {
      if let id = note.anchorId, hidden[id] != nil { continue }
      let anchor = note.anchorId.flatMap { scene.frames[$0] }
      let lines = NoteLines(note.text)
      var rect = CGRect(x: 0, y: 0, width: lines.width, height: 40 + lines.extraHeight)
      if let x = note.x, let y = note.y {
        rect.origin = CGPoint(x: (anchor?.minX ?? 0) + x, y: (anchor?.minY ?? 0) + y)
      } else if let anchor {
        rect.origin = CGPoint(x: anchor.maxX + 32, y: anchor.minY)
        let obstacles = scene.shapes.map { $0.frame.insetBy(dx: -6, dy: -6) }
        while let obstacle = obstacles.first(where: { $0.intersects(rect) }) {
          let next = obstacle.maxY + 16
          guard next > rect.minY, next < 1e9 else { throw ProjectError("Invalid frame") }
          rect.origin.y = next
        }
      } else {
        rect.origin.y = (scene.shapes.map(\.frame.maxY).max() ?? 0) + 32
      }
      scene.noteFrames[note.id] = rect
      if let anchor {
        func edge(_ box: CGRect, toward other: CGRect) -> CGPoint {
          let dx = other.midX - box.midX
          let dy = other.midY - box.midY
          let scale = max(1, abs(dx) * 2 / box.width, abs(dy) * 2 / box.height)
          return CGPoint(x: box.midX + dx / scale, y: box.midY + dy / scale)
        }
        scene.shapes.append(
          .path(
            [edge(anchor, toward: rect), edge(rect, toward: anchor)], dash: true,
            stroke: palette.noteStroke, width: 1))
      }
      let style = palette.readable(note.resolved(project))
      if scene.frames.values.contains(where: { $0.intersects(rect) }) {
        scene.warnings.append("Note overlaps element: \(note.id)")
      }
      scene.shapes += lines.shapes(
        in: rect, fill: style?.fill ?? palette.noteFill,
        stroke: style?.stroke ?? palette.noteStroke,
        width: style?.lineWidth ?? 1.5)
      lines.draw(in: &scene, x: rect.midX, baseline: rect.minY + 25, color: style?.text)
    }
    if diagram.type == .sequence { scene.frameSequence(named: diagram.name) }
    for shape in scene.shapes {
      let frame = shape.frame
      bounds = bounds.union(frame)
      if case .text(let value, _, let size, let bold, _, let italic, _) = shape {
        drawing.append((frame.insetBy(dx: -4, dy: -4), lineFor(value, size, bold, italic: italic)))
      } else {
        drawing.append((frame.insetBy(dx: -8, dy: -8), nil))
      }
    }
    contentBounds = bounds.integral
    bounds = bounds.insetBy(dx: -margin, dy: -margin).integral
    if !scene.shapes.isEmpty
      && ![bounds.minX, bounds.maxX, bounds.minY, bounds.maxY].allSatisfy({ abs($0) < 1e9 })
    {
      throw ProjectError("Geometry out of preview range")
    }
  }

  public func drawScene(_ context: CGContext) {
    let clip = context.boundingBoxOfClipPath
    for i in drawing.indices where drawing[i].frame.intersects(clip) {
      scene.shapes[i].draw(context, line: drawing[i].line)
    }
  }
  private func draw(_ context: CGContext, transparent: Bool) {
    context.translateBy(x: -bounds.minX, y: bounds.maxY)
    context.scaleBy(x: 1, y: -1)
    if !transparent {
      context.setFillColor(CGColor.white)
      context.fill(bounds)
    }
    drawScene(context)
  }
  public func render(format: String, transparent: Bool = false, scale: Double = 2) throws -> Data {
    guard scale > 0, scale <= 16, !scene.shapes.isEmpty
    else {
      throw ProjectError("Empty or oversized preview")
    }
    let output = NSMutableData()
    let failure = ProjectError("Cannot create \(format) preview")
    switch format {
    case "svg":
      let background =
        transparent
        ? ""
        : #"<rect x="\#(bounds.minX)" y="\#(bounds.minY)" width="100%" height="100%" fill="white"/>"#
      let header =
        #"<svg xmlns="http://www.w3.org/2000/svg" font-family="Helvetica, sans-serif" viewBox="\#(bounds.minX) \#(bounds.minY) \#(bounds.width) \#(bounds.height)">"#
      return Data(
        ([header, background] + scene.shapes.map(\.svg) + ["</svg>"]).joined(separator: "\n").utf8)
    case "png":
      let w = Int(ceil(bounds.width * scale))
      let h = Int(ceil(bounds.height * scale))
      guard w > 0, h > 0, w <= 32000, h <= 32000, w * h <= 32_000_000,
        let context = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw failure }
      context.scaleBy(x: scale, y: scale)
      draw(context, transparent: transparent)
      guard let image = context.makeImage(),
        let writer = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil)
      else { throw failure }
      CGImageDestinationAddImage(writer, image, nil)
      guard CGImageDestinationFinalize(writer) else { throw failure }
    case "pdf":
      var page = CGRect(origin: .zero, size: bounds.size)
      guard let consumer = CGDataConsumer(data: output),
        let context = CGContext(consumer: consumer, mediaBox: &page, nil)
      else { throw failure }
      context.beginPDFPage(nil)
      draw(context, transparent: transparent)
      context.endPDFPage()
      context.closePDF()
    default: throw ProjectError("Expected .png, .svg or .pdf output")
    }
    return output as Data
  }

}

extension Preview {
  /// Render an isolated tool sample. The editor places its text field over the omitted title.
  package struct Placement {
    private let sample: Preview
    package let isParticipant: Bool
    package let titleFrame: CGRect
    package let frame: CGRect

    package init(
      diagram: Diagram.Kind, kind: String, title: String, size: CGSize?, palette: Palette
    ) throws {
      isParticipant = diagram == .sequence && kind != "Note"
      let empty = try Project.empty().addingDiagram("Preview", kind: diagram)
      let id = empty.diagrams[0].id
      let draft: Project
      if kind == "Note" {
        draft = try empty.addingNote(title, in: id, at: .zero)
      } else if let size, kind == "package" || kind == "system" || kind == "swimlane" {
        draft = try empty.framing(
          Container(
            id: UUID(), name: title, x: 0, y: 0,
            width: size.width, height: size.height), in: id)
      } else {
        draft = try empty.adding(title, kind: kind, in: id, at: .zero)
      }
      var preview = try Preview(
        project: draft, diagram: draft.diagrams[0], margin: 0, palette: palette)
      guard
        let bounds = preview.frames.values.first ?? preview.containerFrames.values.first
          ?? preview.noteFrames.values.first
      else { throw ProjectError("Missing placement frame") }
      frame = bounds
      if ActivityKind(rawValue: kind)?.hasTitle == false {
        titleFrame = bounds
        sample = preview
        return
      }
      guard
        let index = preview.scene.shapes.firstIndex(where: { shape in
          if case .text(let value, _, _, _, _, _, _) = shape { return value == title }
          return false
        })
      else { throw ProjectError("Invalid placement preview") }
      titleFrame = preview.scene.shapes.remove(at: index).frame
      preview.drawing.remove(at: index)
      sample = preview
    }

    package func draw(in context: CGContext) { sample.drawScene(context) }
  }
}
