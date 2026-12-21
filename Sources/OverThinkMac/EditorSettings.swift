import OverThinkCore
import SwiftUI

extension FocusedValues {
  @Entry var inSettings: Bool? = nil
}

enum Theme: String, CaseIterable {
  case system = "System theme"
  case light = "Light"
  case dark = "Dark"
  var scheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

enum ToolPosition: String, CaseIterable {
  case top = "Top"
  case bottom = "Bottom"
  case left = "Left"
  case right = "Right"
  var vertical: Bool { self == .left || self == .right }
}

struct EditorSettings: View {
  @AppStorage("theme") var theme = Theme.system
  @AppStorage("toolPosition") var position = ToolPosition.top
  @AppStorage("doubleClickCreation") var create = true
  @AppStorage("autosave") var autosave = true
  @AppStorage("newRouting") var routing = Routing.auto
  @AppStorage("newRadius") var radius = 7.0
  @AppStorage("showArrowBar") var arrows = true

  @AppStorage("showQuotes") private var quotes = true
  @AppStorage("showGarland") private var garland = false
  @AppStorage("showSnow") private var snow = false
  @AppStorage("character") private var character = "off"

  var body: some View {
    Form {
      Picker(localized("Theme"), selection: $theme) {
        ForEach(Theme.allCases, id: \.self) { Text(localized($0.rawValue)) }
      }
      Picker(localized("Tool palette"), selection: $position) {
        ForEach(ToolPosition.allCases, id: \.self) { Text(localized($0.rawValue)) }
      }
      Toggle(localized("Double-click empty canvas to create an element"), isOn: $create)
      Toggle(localized("Autosave projects"), isOn: $autosave)
      Toggle(localized("Quick arrow bar"), isOn: $arrows)
      Section(localized("New connections")) {
        Picker(localized("Routing"), selection: $routing) {
          ForEach(Routing.allCases, id: \.self) { Text(localized($0.rawValue)).tag($0) }
        }
        Stepper(
          localized("Corner radius") + " · " + radius.formatted() + " pt", value: $radius,
          in: 0...512)
      }
      Section(localized("Decor")) {
        Picker(localized("Show character"), selection: $character) {
          Text(localized("Disabled")).tag("off")
          Text(localized("Alina")).tag("alina")
          Text(localized("Litovkin")).tag("litovkin")
        }.pickerStyle(.menu)
        Toggle(localized("Show quotes"), isOn: $quotes)
        Toggle(localized("Holiday lights"), isOn: $garland)
        Toggle(localized("Falling snow"), isOn: $snow)
      }
    }.formStyle(.grouped).frame(width: 460, height: 590)
      .overlay { Snowfall() }
      .preferredColorScheme(theme.scheme)
      .focusedSceneValue(\.inSettings, true)
  }
}

struct ToolInset: ViewModifier {
  @State private var canvas = CGRect.zero
  @GestureState private var dragging: Creation?
  let editor: Editor
  @AppStorage("toolPosition") var position = ToolPosition.top
  func body(content: Content) -> some View {
    let layout =
      position.vertical ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
    let tools = ToolGrid(
      editor: editor, vertical: position.vertical, canvas: canvas, dragging: $dragging
    ).disabled(editor.readOnly)
    layout {
      if position == .top || position == .left { tools }
      content
        .onGeometryChange(for: CGRect.self) {
          $0.frame(in: .global)
        } action: {
          canvas = $0
        }
        .overlay(alignment: .topLeading) {
          if let dragging {
            CreationOverlay(editor: editor, creation: dragging, dragging: true)
              .allowsHitTesting(false).clipped()
          }
        }
      if position == .bottom || position == .right { tools }
    }
    .overlayPreferenceValue(HoveredTool.self) { tool in
      if let tool, dragging == nil {
        GeometryReader { area in
          let button = area[tool.bounds]
          let size = area.size
          let edge = position
          ToolHint(title: tool.title).fixedSize()
            .visualEffect { content, hint in
              let offset = edge.hintOffset(for: button, hint: hint.size, in: size)
              return content.offset(x: offset.x, y: offset.y)
            }
        }.allowsHitTesting(false)
      }
    }
  }
}
