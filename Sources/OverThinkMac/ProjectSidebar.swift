import SwiftUI

struct ProjectSidebar: View {
  @Bindable var editor: Editor
  @AppStorage("sidebarNavigationFraction") private var fraction = 0.4

  var body: some View {
    GeometryReader { geometry in
      let inspector = Inspector(editor: editor)
      let height = geometry.size.height
      let limits = 145...max(145, height - 180)
      let top = min(max(height * fraction, limits.lowerBound), limits.upperBound)
      VStack(spacing: 0) {
        navigation.frame(height: inspector.hasContent ? top : nil)
        if inspector.hasContent {
          Divider().frame(height: 12).overlay {
            SidebarDivider { delta in
              let position = min(max(top + delta, limits.lowerBound), limits.upperBound)
              if height > 0 { fraction = position / height }
            }
          }
          inspector
            .environment(\.compactInspector, geometry.size.width < 280)
        }
      }
    }
  }

  private var navigation: some View {
    VStack(spacing: 0) {
      Picker("", selection: $editor.stylesTab) {
        Text(localized("Diagrams")).tag(false)
        Text(localized("Styles")).tag(true)
      }.labelsHidden().pickerStyle(.segmented).buttonSizing(.flexible).padding(12)
      if !editor.stylesTab {
        Button(localized("Add Diagram"), systemImage: "plus") { editor.action = "Diagram" }
          .buttonSizing(.flexible).padding(.horizontal, 12)
          .disabled(editor.project == nil || editor.readOnly).padding(.bottom, 12)
      }
      ScrollView {
        if editor.stylesTab {
          StyleLibrary(editor: editor)
        } else {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(editor.project?.diagrams ?? [], id: \.id) { diagram in
              DiagramRow(editor: editor, diagram: diagram)
            }
          }.padding(.horizontal, 12)
        }
      }
    }
  }
}

private struct SidebarDivider: NSViewRepresentable {
  let resize: (CGFloat) -> Void

  func makeNSView(context: Context) -> Handle { Handle() }

  func updateNSView(_ view: Handle, context: Context) {
    view.resize = resize
  }

  final class Handle: NSView {
    var resize: ((CGFloat) -> Void)?
    private var drag: ((CGFloat) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
      addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
      // Keep the starting layout as the reference while SwiftUI updates the divider.
      let start = event.locationInWindow.y
      drag = { [resize] y in resize?(start - y) }
    }

    override func mouseDragged(with event: NSEvent) {
      drag?(event.locationInWindow.y)
    }

    override func mouseUp(with event: NSEvent) {
      drag = nil
    }
  }
}

extension EnvironmentValues {

  @Entry var compactInspector = false
}

struct InspectorRow<Fields: View>: View {
  @Environment(\.compactInspector) private var compact
  let title: String
  @ViewBuilder let fields: () -> Fields

  var body: some View {
    let layout =
      compact
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 8))
    layout {
      Text(title).font(compact ? .caption : .body)
      HStack { fields() }.frame(maxWidth: .infinity, alignment: compact ? .leading : .trailing)
    }
  }
}
