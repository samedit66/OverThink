import SwiftUI

struct Decoration: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var phase
  @AppStorage("pauseDecorations") private var paused = false
  @State private var frozen: Double?
  @State private var elapsed = 0.0
  let draw: (inout GraphicsContext, CGSize, Double) -> Void

  var body: some View {
    let stop = paused || reduceMotion || phase != .active
    TimelineView(.animation(minimumInterval: 1 / 24, paused: stop)) {
      frame in
      Canvas { context, size in
        draw(&context, size, (frozen ?? frame.date.timeIntervalSinceReferenceDate) - elapsed)
      }
    }
    .onChange(of: stop, initial: true) {
      let now = Date.timeIntervalSinceReferenceDate
      if stop {
        frozen = now
      } else if let frozen {
        elapsed += now - frozen
        self.frozen = nil
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

struct Garland: View {
  @AppStorage("decorationIntensity") private var intensity = 2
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
          let count = 4 + 2 * min(3, max(1, intensity))
          for bulb in 0..<count {
            let index = span * count + bulb
            let t = (Double(bulb) + 0.5) / Double(count)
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
  @AppStorage("decorationIntensity") private var intensity = 2
  @AppStorage("showSnow") private var enabled = false
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    if enabled {
      Decoration { context, size, time in
        guard size.width > 0, size.height > 0 else { return }
        var flake = context.resolve(Image(systemName: "snowflake"))
        flake.shading = .color(scheme == .dark ? .white : .cyan)
        let count = min(
          180, Int(size.width * size.height * Double(min(3, max(1, intensity))) / 24000))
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

struct Atmosphere: View {
  @AppStorage("theme") private var theme = Theme.system
  var body: some View {
    ZStack {
      Snowfall()
      if theme.effect != nil { ThemeParticles(theme: theme).id(theme) }
    }.clipped().allowsHitTesting(false).accessibilityHidden(true)
  }
}

private struct ThemeParticles: View {
  let theme: Theme
  @AppStorage private var enabled: Bool
  @AppStorage("decorationIntensity") private var intensity = 2
  init(theme: Theme) {
    self.theme = theme
    _enabled = AppStorage(wrappedValue: true, theme.effectKey)
  }
  var body: some View {
    if enabled {
      let accent = Brand.violet
      Decoration { c, size, time in
        let count = min(
          110, Int(size.width * size.height * Double(min(3, max(1, intensity))) / 34000))
        let star = c.resolve(Text("⭐").font(.system(size: 15)))
        let glint = c.resolve(Text("✨").font(.system(size: 13)))
        var crystal = c.resolve(Image(systemName: "sparkle"))
        crystal.shading = .color(accent)
        for index in 0..<count {
          let i = Double(index)
          let depth = (i * 0.733).truncatingRemainder(dividingBy: 1)
          let x = (0.03 + i * 0.618).truncatingRemainder(dividingBy: 1) * size.width
          let y = (0.11 + i * 0.327).truncatingRemainder(dividingBy: 1) * size.height
          var particle = c
          switch theme {
          case .starStruck:
            let h = (time * (25 + depth * 24) + i * 123).truncatingRemainder(
              dividingBy: size.height + 40)
            particle.translateBy(x: x + 9 * sin(i + time * 0.55), y: h - 20)
            particle.rotate(by: .radians(sin(time + i) * 0.4))
            particle.opacity = 0.43 + depth * 0.42
            particle.draw(index % 3 == 0 ? glint : star, at: .zero)
          case .icedOut:
            let power = (1 + sin(time * (1 + depth) + i * 3.1)) / 2
            let r = 3 + power * 6
            particle.translateBy(x: x, y: y)
            particle.rotate(by: .radians(power * 0.4))
            particle.opacity = 0.09 + power * 0.6
            particle.draw(crystal, in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
          case .blood:
            let phase = (time / 3.2 + i * 0.33).truncatingRemainder(dividingBy: 1)
            let power = max(0, 1 - abs(phase - 0.31) * 12, 0.8 - abs(phase - 0.48) * 10)
            let r = 1.6 + depth + power * 2
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            particle.fill(
              Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)),
              with: .color(accent.opacity(power * 0.13)))
            particle.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.25 + power * 0.65)))
          default: break
          }
        }
      }
    }
  }
}
