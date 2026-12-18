import CoreGraphics
import Foundation
import ImageIO

extension Project {
  package func comparison(to next: Project, selector: String?, categories: Set<String>? = nil)
    throws -> Data
  {
    let d = (try? next.select(selector)) ?? (try? select(selector))
    guard let d else { throw ProjectError("diagram_not_found") }
    let old = try diagrams.first(where: { $0.id == d.id }).map {
      try Preview(project: self, diagram: $0)
    }
    let new = try next.diagrams.first(where: { $0.id == d.id }).map {
      try Preview(project: next, diagram: $0)
    }
    let bounds = (old?.bounds ?? .null).union(new?.bounds ?? .null)
    guard !bounds.isNull, bounds.width > 0, bounds.height > 0, bounds.width <= 16000,
      bounds.height <= 16000, bounds.width * bounds.height <= 8_000_000,
      let ctx = CGContext(
        data: nil, width: Int(bounds.width * 2), height: Int(bounds.height * 2),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw ProjectError("Empty or oversized comparison") }
    ctx.scaleBy(x: 2, y: 2)
    ctx.translateBy(x: -bounds.minX, y: bounds.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(CGColor.white)
    ctx.fill(bounds)
    let edits = try changes(to: next).filter { categories?.contains($0.category) ?? true }
    var changed = Set(
      edits.flatMap { $0.path.split(separator: "/").compactMap { UUID(uuidString: String($0)) } })
    for participant in d.sequence?.participants ?? [] {
      if let id = participant.classId, changed.contains(id) { changed.insert(participant.id) }
    }
    for event in d.sequence?.orderedEvents ?? [] {
      if let id = event.operationId, changed.contains(id) { changed.insert(event.id) }
    }
    var styled = d
    styled.visitStyles { id, appearance in
      if let name = appearance.name,
        edits.contains(where: { $0.path.hasPrefix("/styles/" + name + "/") || $0.path == "/styles" }
        )
      {
        changed.insert(id)
      }
    }
    func boxes(_ v: Preview?) -> [UUID: CGRect] {
      guard let v else { return [:] }
      return v.frames.merging(v.containerFrames) { a, _ in a }.merging(v.noteFrames) { a, _ in a }
    }
    let a = boxes(old)
    let b = boxes(new)
    let red = CGColor(red: 0.85, green: 0.13, blue: 0.2, alpha: 1)
    let green = CGColor(red: 0.02, green: 0.62, blue: 0.33, alpha: 1)
    let amber = CGColor(red: 0.95, green: 0.54, blue: 0.05, alpha: 1)
    ctx.setLineWidth(2.5)
    for (id, r) in a
    where (b[id] == nil && categories?.contains("model") != false)
      || (b[id] != nil && b[id] != r && categories?.contains("geometry") != false)
    {
      ctx.saveGState()
      ctx.clip(to: r.insetBy(dx: -1, dy: -1))
      ctx.setAlpha(0.35)
      old?.drawScene(ctx)
      ctx.restoreGState()
      ctx.setStrokeColor(b[id] == nil ? red : amber)
      ctx.setLineDash(phase: 0, lengths: [5, 4])
      ctx.stroke(r.insetBy(dx: -3, dy: -3))
      ctx.setLineDash(phase: 0, lengths: [])
    }
    ctx.saveGState()
    new?.drawScene(ctx)
    ctx.restoreGState()
    for (id, r) in b
    where (a[id] == nil && categories?.contains("model") != false) || changed.contains(id)
      || (a[id] != nil && a[id] != r && categories?.contains("geometry") != false)
    {
      ctx.setStrokeColor(a[id] == nil ? green : amber)
      ctx.stroke(r.insetBy(dx: -3, dy: -3))
    }
    for id in changed {
      let before = old?.connectionPoints(id)
      let after = new?.connectionPoints(id)
      guard let points = after ?? before, points.count > 1 else { continue }
      ctx.setStrokeColor(after == nil ? red : before == nil ? green : amber)
      ctx.setAlpha(0.65)
      ctx.strokeLineSegments(between: zip(points, points.dropFirst()).flatMap { [$0, $1] })
    }
    let data = NSMutableData()
    guard let image = ctx.makeImage(),
      let writer = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
    else { throw ProjectError("Comparison render failed") }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else {
      throw ProjectError("Comparison encoding failed")
    }
    return data as Data
  }
}
