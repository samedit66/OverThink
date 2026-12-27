import SwiftUI

struct DecorationSettings: View {
  @AppStorage("theme") private var theme = Theme.system
  @AppStorage("showQuotes") private var quotes = true
  @AppStorage("showGarland") private var garland = false
  @AppStorage("showSnow") private var snow = false
  @AppStorage("character") private var character = "off"
  @AppStorage("decorationIntensity") private var intensity = 2
  @AppStorage("pauseDecorations") private var paused = false
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    Form {
      Section(localized("Theme")) {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
          ForEach(Theme.allCases, id: \.self) { choice in
            Button {
              theme = choice
            } label: {
              ThemeSample(theme: choice, selected: theme == choice)
            }.buttonStyle(.plain).accessibilityAddTraits(theme == choice ? .isSelected : [])
          }
        }.padding(.vertical, 4)
        if let effect = theme.effect {
          EffectToggle(key: theme.effectKey, title: effect).id(theme)
        }
      }
      Section(localized("Extras")) {
        Toggle(isOn: $garland) {
          Text(localized("New Year"))
          Text(localized("Lights on connections and the welcome screen"))
        }
        Toggle(localized("Falling snow"), isOn: $snow)
        Picker(localized("Show character"), selection: $character) {
          Text(localized("Disabled")).tag("off")
          Text(localized("Alina")).tag("alina")
          Text(localized("Litovkin")).tag("litovkin")
        }
        Toggle(localized("Show quotes"), isOn: $quotes)
      }
      Section {
        Picker(localized("Intensity"), selection: $intensity) {
          Text(localized("Subtle")).tag(1)
          Text(localized("Medium")).tag(2)
          Text(localized("Bright")).tag(3)
        }.pickerStyle(.segmented)
        if reduced {
          Text(localized("Reduced Motion is enabled in macOS."))
        } else {
          Toggle(localized("Pause effects"), isOn: $paused)
        }
      } header: {
        Text(localized("Animation"))
      } footer: {
        Text(localized("Editor decorations are excluded from export."))
      }
    }.formStyle(.grouped).toggleStyle(.switch)
  }
}

private struct EffectToggle: View {
  @AppStorage var enabled: Bool
  let title: String
  init(key: String, title: String) {
    _enabled = AppStorage(wrappedValue: true, key)
    self.title = title
  }
  var body: some View { Toggle(localized(title), isOn: $enabled) }
}

private struct ThemeSample: View {
  let theme: Theme
  let selected: Bool
  var body: some View {
    let colors = theme.palette(.light).colors
    let dark = theme == .dark
    let accent = Color(nsColor: NSColor(rgb: colors?.accent ?? (dark ? "#BCA2FF" : "#6843CC")))
    let surface = Color(nsColor: NSColor(rgb: colors?.surface ?? (dark ? "#2C2C2E" : "#FFFFFF")))
    let bg = Color(nsColor: NSColor(rgb: colors?.background ?? (dark ? "#18181B" : "#F5F5F8")))
    VStack(spacing: 5) {
      ZStack {
        if theme == .system {
          HStack(spacing: 0) {
            Color.white
            Color.black
          }
          Image(systemName: "circle.lefthalf.filled").foregroundStyle(.gray)
        } else {
          bg
          Rectangle().fill(accent.opacity(0.65)).frame(width: 35, height: 1)
          HStack(spacing: 16) {
            ForEach(
              [accent, Color(nsColor: NSColor(rgb: colors?.badge(.blue) ?? "#438DCD"))], id: \.self
            ) { color in
              VStack(spacing: 0) {
                color.frame(height: 7)
                surface.frame(height: 12)
              }
              .frame(width: 29).clipShape(RoundedRectangle(cornerRadius: 4))
              .overlay(RoundedRectangle(cornerRadius: 4).stroke(color.opacity(0.55)))
            }
          }
        }
      }.frame(height: 37).clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(
          RoundedRectangle(cornerRadius: 7).stroke(
            selected ? Brand.violet : Brand.line, lineWidth: selected ? 2 : 1))
      HStack(spacing: 4) {
        if selected { Image(systemName: "checkmark") }
        Text(localized(theme.rawValue))
      }.font(.caption)
    }.padding(.horizontal, 3)
  }
}
