import OverThinkCore
import SwiftUI

extension FocusedValues {
  @Entry var inSettings: Bool? = nil
}

enum Theme: String, CaseIterable {
  case system = "System theme"
  case light = "Light"
  case dark = "Dark"
  case icedOut = "Iced Out"
  case starStruck = "Star Struck"
  case blood = "Blood"
  func palette(_ scheme: ColorScheme) -> OverThinkCore.Preview.Palette {
    switch self {
    case .icedOut: .icedOut
    case .starStruck: .starStruck
    case .blood: .blood
    case .light: .editor
    case .dark: .dark
    case .system: scheme == .dark ? .dark : .editor
    }
  }
  var effect: String? {
    switch self {
    case .icedOut: "Crystal shimmer"
    case .starStruck: "Falling stars"
    case .blood: "Ruby pulse"
    default: nil
    }
  }
  var effectKey: String { "themeEffect." + rawValue }
  var scheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light, .icedOut: .light
    case .dark, .starStruck, .blood: .dark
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
  @AppStorage("splitInspector") var splitInspector = false
  @AppStorage("theme") var theme = Theme.system
  @AppStorage("toolPosition") var position = ToolPosition.top
  @AppStorage("doubleClickCreation") var create = true
  @AppStorage("autosave") var autosave = true
  @AppStorage("connectOnHover") var connectOnHover = false
  @AppStorage("newRouting") var routing = Routing.straight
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
      Picker("Инспектор", selection: $splitInspector) {
        Text("Вместо списка диаграмм").tag(false)
        Text("Под списком диаграмм").tag(true)
      }
      Toggle(localized("Double-click empty canvas to create an element"), isOn: $create)
      Toggle(localized("Autosave projects"), isOn: $autosave)
      Toggle(localized("Quick arrow bar"), isOn: $arrows)
      Section(localized("New connections")) {
        Toggle(localized("Connect on hover"), isOn: $connectOnHover)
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
    let edge: Alignment =
      switch position {
      case .top: .top
      case .bottom: .bottom
      case .left: .leading
      case .right: .trailing
      }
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
      .overlay(alignment: edge) {
        if !editor.readOnly && editor.creation == nil && editor.renaming == nil
          && editor.noteEdit == nil && editor.sectionEdit == nil && editor.captionEdit == nil
        {
          ToolGrid(editor: editor, vertical: position.vertical, canvas: canvas, dragging: $dragging)
            .padding(15)
        }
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
