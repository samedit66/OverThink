import OverThinkCore
import SwiftUI

struct ConnectionLights: View {
  let editor: Editor
  let preview: OverThinkCore.Preview?
  @AppStorage("showGarland") private var enabled = false
  @AppStorage("decorationIntensity") private var intensity = 2

  // Keep the endpoints clear of arrowheads. Sample by arc length, including rounded routes.
  static func points(_ path: [CGPoint], zoom: CGFloat, offset: CGSize, intensity: Int) -> [CGPoint]
  {
    guard path.count > 1 else { return [] }
    let segments = zip(path, path.dropFirst()).map { a, b in hypot(b.x - a.x, b.y - a.y) * zoom }
    let length = segments.reduce(0, +)
    guard length.isFinite, length >= 42 else { return [] }
    let spacing: CGFloat = intensity == 1 ? 46 : intensity == 3 ? 22 : 31
    let count = Int(min(256, max(1, ((length - 20) / spacing).rounded())))
    var result: [CGPoint] = []
    var start: CGFloat = 0
    var index = 0
    for (i, len) in segments.enumerated() where len > 0 {
      while index < count {
        let d = 10 + (CGFloat(index) + 0.5) * (length - 20) / CGFloat(count)
        guard d <= start + len else { break }
        let a = path[i]
        let b = path[i + 1]
        let t = (d - start) / len
        result.append(
          CGPoint(
            x: (a.x + (b.x - a.x) * t) * zoom + offset.width,
            y: (a.y + (b.y - a.y) * t) * zoom + offset.height))
        index += 1
      }
      start += len
    }
    return result
  }

  var body: some View {
    if enabled, let preview, !editor.movingCards {
      let zoom = editor.zoom
      let offset = editor.offset
      let paths = preview.connectionPaths
      let lights = paths.compactMap { id, path -> [CGPoint]? in
        guard id != editor.selectedConnection else { return nil }
        let label = preview.labelFrame(id).map {
          $0.applying(
            CGAffineTransform(translationX: offset.width, y: offset.height).scaledBy(
              x: zoom, y: zoom)
          ).insetBy(dx: -6, dy: -7)
        }
        return Self.points(path, zoom: zoom, offset: offset, intensity: intensity).filter {
          label?.contains($0) != true
        }
      }
      if !lights.isEmpty {
        Decoration { c, size, time in
          let colors: [Color] = [.orange, .pink, .mint, .cyan, .yellow]
          let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -8, dy: -8)
          for route in lights {
            for (i, p) in route.enumerated() where bounds.contains(p) {
              let color = colors[i % colors.count]
              let glow = 0.7 + 0.3 * sin(time * 2.1 + Double(i) * 2.4)
              let lamp = CGRect(x: p.x - 3.5, y: p.y - 2, width: 7, height: 9)
              c.fill(
                Path(ellipseIn: lamp.insetBy(dx: -3, dy: -3)),
                with: .color(color.opacity(glow * 0.22)))
              c.fill(Path(roundedRect: lamp, cornerRadius: 3.5), with: .color(color.opacity(glow)))
              c.fill(
                Path(ellipseIn: CGRect(x: p.x - 2, y: p.y, width: 2, height: 2)),
                with: .color(.white.opacity(glow)))
            }
          }
        }
      }
    }
  }
}
