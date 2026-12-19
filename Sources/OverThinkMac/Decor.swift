import SwiftUI

private struct Decoration: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var phase
  let draw: (inout GraphicsContext, CGSize, Double) -> Void

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || phase != .active)) {
      frame in
      Canvas { context, size in
        draw(&context, size, reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

struct Garland: View {
  @AppStorage("showGarland") private var enabled = false

  var body: some View {
    if enabled {
      Decoration { context, size, time in
        let spans = max(1, Int((size.width / 300).rounded()))
        let width = size.width / Double(spans)
        let colors: [Color] = [.red, .orange, .mint, .purple, .yellow]
        for span in 0..<spans {
          let start = Double(span) * width
          var wire = Path()
          wire.move(to: CGPoint(x: start, y: 0))
          wire.addQuadCurve(
            to: CGPoint(x: start + width, y: 0), control: CGPoint(x: start + width / 2, y: 72))
          context.stroke(wire, with: .color(.secondary), lineWidth: 1.5)
          for bulb in 0..<8 {
            let index = span * 8 + bulb
            let t = (Double(bulb) + 0.5) / 8
            let x = start + width * t
            let y = 144 * t * (1 - t)
            let color = colors[index % colors.count]
            context.fill(
              Path(CGRect(x: x - 3, y: y, width: 6, height: 7)), with: .color(.secondary))
            var light = context
            light.opacity = 0.72 + 0.28 * sin(time * 2 + Double(index) * 2.4)
            light.addFilter(.shadow(color: color, radius: 5))
            light.fill(
              Path(ellipseIn: CGRect(x: x - 5, y: y + 6, width: 10, height: 15)),
              with: .color(color))
          }
        }
      }.frame(height: 68)
    }
  }
}

struct Snowfall: View {
  @AppStorage("showSnow") private var enabled = false
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    if enabled {
      Decoration { context, size, time in
        guard size.width > 0, size.height > 0 else { return }
        var flake = context.resolve(Image(systemName: "snowflake"))
        flake.shading = .color(scheme == .dark ? .white : .cyan)
        let count = min(180, Int(size.width * size.height / 12000))
        for index in 0..<count {
          let i = Double(index)
          let depth = (i * 0.618).truncatingRemainder(dividingBy: 1)
          let x = (i * 0.4142).truncatingRemainder(dividingBy: 1) * size.width
          let y = (time * (22 + depth * 30) + i * 137).truncatingRemainder(
            dividingBy: size.height + 32)
          var particle = context
          particle.translateBy(x: x + 14 * sin(time * 0.7 + i), y: y - 16)
          particle.rotate(by: .radians(time * (depth - 0.5) + i))
          particle.opacity = 0.16 + depth * 0.28
          let radius = 3 + depth * 4
          particle.draw(
            flake, in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        }
      }
    }
  }
}
