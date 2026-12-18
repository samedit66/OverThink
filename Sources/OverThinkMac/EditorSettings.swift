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
  @AppStorage("showArrowBar") var arrows = true

  var body: some View {
    Form {
      Picker(localized("Theme"), selection: $theme) {
        ForEach(Theme.allCases, id: \.self) { Text(localized($0.rawValue)) }
      }
      Picker(localized("Tool palette"), selection: $position) {
        ForEach(ToolPosition.allCases, id: \.self) { Text(localized($0.rawValue)) }
      }
      Toggle(localized("Double-click empty canvas to create an element"), isOn: $create)
      Toggle(localized("Quick arrow bar"), isOn: $arrows)
    }.formStyle(.grouped).frame(width: 460, height: 230)
      .preferredColorScheme(theme.scheme)
      .focusedSceneValue(\.inSettings, true)
  }
}

struct ToolInset: ViewModifier {
  let editor: Editor
  @AppStorage("toolPosition") var position = ToolPosition.top
  func body(content: Content) -> some View {
    let layout =
      position.vertical ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
    let tools = ToolGrid(editor: editor, vertical: position.vertical).disabled(editor.readOnly)
    layout {
      if position == .top || position == .left { tools }
      content
      if position == .bottom || position == .right { tools }
    }
  }
}
