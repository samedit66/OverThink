import OverThinkCore
import SwiftUI

extension NSColor {
  convenience init(rgb: String) {
    let n = Int(rgb.dropFirst(), radix: 16) ?? 0
    self.init(
      srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255,
      blue: CGFloat(n & 255) / 255, alpha: 1)
  }
  var rgb: String {
    let c = usingColorSpace(.sRGB) ?? .black
    return "#"
      + [c.redComponent, c.greenComponent, c.blueComponent].map {
        String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded()))
      }.joined()
  }
}

struct ColorControls: View {
  let editor: Editor
  let value: Style
  let base: Style
  let lineOnly: Bool
  let update: (Style, Bool) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      if !lineOnly { row("Fill", \.fill) }
      row("Stroke", \.stroke)
      row("Text", \.text)
      HStack {
        Text(localized("Line width"))
        Spacer()
        let width = value.lineWidth ?? base.lineWidth ?? 1.5
        TextField(
          "",
          value: Binding(
            get: { width },
            set: { n in
              guard n.isFinite, n > 0 else { return }
              var next = value
              next.lineWidth = n
              update(next, true)
            }), format: .number
        ).frame(width: 58)
        Stepper("") {
          var next = value
          next.lineWidth = width + 0.5
          update(next, true)
        } onDecrement: {
          var next = value
          next.lineWidth = max(0.5, width - 0.5)
          update(next, true)
        }.labelsHidden()
        reset(value.lineWidth != nil) {
          var next = value
          next.lineWidth = nil
          update(next, true)
        }
      }
    }
  }
  func reset(_ active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: "arrow.counterclockwise") }.buttonStyle(.plain)
      .disabled(!active).opacity(active ? 1 : 0.2).help(localized("Reset"))
  }
  func row(_ title: String, _ key: WritableKeyPath<Style, String?>) -> some View {
    HStack {
      Text(localized(title))
      Spacer()
      HexControl(
        editor: editor, title: localized(title),
        color: value[keyPath: key] ?? base[keyPath: key] ?? "#19171E"
      ) { hex, commit in
        var next = value
        next[keyPath: key] = hex
        update(next, commit)
      }
      reset(value[keyPath: key] != nil) {
        var next = value
        next[keyPath: key] = nil
        update(next, true)
      }
    }
  }
}

struct HexControl: View {
  let editor: Editor
  let title: String
  let color: String
  let update: (String, Bool) -> Void
  @State private var popup = false
  @State private var input: String?
  @FocusState private var focus: Bool
  var body: some View {
    Button {
      popup.toggle()
    } label: {
      RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: NSColor(rgb: color)))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(.primary.opacity(0.19)))
        .frame(width: 36, height: 22)
    }.buttonStyle(.plain).accessibilityLabel(title).popover(isPresented: $popup) {
      ColorPalette(editor: editor, color: color, update: change)
    }
    TextField(title, text: Binding(get: { input ?? color }, set: { input = $0 })).font(
      .body.monospaced()
    ).frame(width: 92)
      .background(CommitOnOutsideClick { submit() }).focused($focus).onSubmit { submit() }.onChange(
        of: focus
      ) { if !focus { submit() } }
      .onExitCommand {
        input = nil
        focus = false
      }
  }
  func submit() {
    guard let input else { return }
    self.input = nil
    let hex = input.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
    guard hex.wholeMatch(of: /#?[A-F0-9]{6}/) != nil else {
      NSSound.beep()
      return
    }
    change(hex.hasPrefix("#") ? hex : "#" + hex, true)
  }
  func change(_ hex: String, _ commit: Bool) {
    if commit {
      editor.recentColors = [hex] + Array(editor.recentColors.filter { $0 != hex }.prefix(7))
    }
    update(hex, commit)
  }
}

struct ColorPalette: View {
  let editor: Editor
  let update: (String, Bool) -> Void
  @State private var hue: CGFloat
  @State private var saturation: CGFloat
  @State private var brightness: CGFloat
  init(editor: Editor, color: String, update: @escaping (String, Bool) -> Void) {
    self.editor = editor
    self.update = update
    let c = NSColor(rgb: color)
    _hue = State(initialValue: c.hueComponent)
    _saturation = State(initialValue: c.saturationComponent)
    _brightness = State(initialValue: c.brightnessComponent)
  }
  var selected: NSColor {
    NSColor(calibratedHue: hue, saturation: saturation, brightness: brightness, alpha: 1)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      LinearGradient(
        colors: [.white, Color(hue: hue, saturation: 1, brightness: 1)], startPoint: .leading,
        endPoint: .trailing
      )
      .overlay(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
      .frame(width: 224, height: 132).clipShape(RoundedRectangle(cornerRadius: 7))
      .overlay(alignment: .topLeading) {
        marker.offset(x: saturation * 224 - 6, y: (1 - brightness) * 132 - 6)
      }
      .contentShape(Rectangle()).gesture(drag(false))
      LinearGradient(
        colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) },
        startPoint: .leading, endPoint: .trailing
      )
      .frame(width: 224, height: 14).clipShape(Capsule())
      .overlay(alignment: .leading) { marker.offset(x: hue * 224 - 6) }.gesture(drag(true))
      HStack {
        Text(selected.rgb).monospaced()
        Spacer()
        Button {
          NSColorSampler().show { c in if let hex = c?.rgb { Task { @MainActor in pick(hex) } } }
        } label: {
          Image(systemName: "eyedropper")
        }.help(localized("Eyedropper"))
      }
      swatches("Recent colors", editor.recentColors)
      let styles = editor.project?.document.styles ?? [:]
      let colors = styles.keys.sorted().flatMap { key in
        [styles[key]?.fill, styles[key]?.stroke, styles[key]?.text].compactMap { $0 }
      }
      swatches("Project colors", Array(Set(colors)).sorted())
    }.padding(16).frame(width: 256)
  }
  var marker: some View {
    Circle().stroke(.white, lineWidth: 2).frame(width: 12, height: 12).shadow(radius: 2)
      .allowsHitTesting(false)
  }
  func drag(_ rainbow: Bool) -> some Gesture {
    DragGesture(minimumDistance: 0).onChanged { v in
      let x = max(0, min(1, v.location.x / 224))
      if rainbow {
        hue = x
      } else {
        saturation = x
        brightness = 1 - max(0, min(1, v.location.y / 132))
      }
      update(selected.rgb, false)
    }.onEnded { _ in update(selected.rgb, true) }
  }
  func pick(_ hex: String) {
    let c = NSColor(rgb: hex)
    hue = c.hueComponent
    saturation = c.saturationComponent
    brightness = c.brightnessComponent
    update(hex, true)
  }
  @ViewBuilder func swatches(_ name: String, _ colors: [String]) -> some View {
    if !colors.isEmpty {
      Text(localized(name)).font(.caption).foregroundStyle(.secondary)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8)) {
        ForEach(colors, id: \.self) { hex in
          Button {
            pick(hex)
          } label: {
            RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: NSColor(rgb: hex))).frame(
              height: 20
            )
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.primary.opacity(0.2)))
          }.buttonStyle(.plain).help(hex)
        }
      }
    }
  }
}
