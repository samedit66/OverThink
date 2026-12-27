import SwiftUI

struct ProjectSidebar: View {
  @Bindable var editor: Editor
  @AppStorage("sidebarNavigationFraction") private var fraction = 0.4

  @Binding var expanded: Bool
  let hideInspector: Bool

  var body: some View {
    GeometryReader { geometry in
      let inspector = Inspector(editor: editor, expanded: $expanded)
      let visible = !hideInspector && inspector.hasContent && editor.sectionEdit == nil
      let height = geometry.size.height
      let limits = 145...max(145, height - 180)
      let top = min(max(height * fraction, limits.lowerBound), limits.upperBound)
      VStack(spacing: 0) {
        if !visible || !expanded {
          navigation.frame(height: visible ? top : nil)
        }
        if visible && !expanded {
          Divider().frame(height: 12)
            .overlay { Capsule().fill(.secondary).frame(width: 32, height: 3) }
            .overlay {
              SidebarDivider { delta in
                let position = min(max(top + delta, limits.lowerBound), limits.upperBound)
                if height > 0 { fraction = position / height }
              }
            }
        }
        if visible {
          inspector
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.bottom, 8)
            .environment(\.compactInspector, geometry.size.width < 280)
        }
      }
      .onChange(of: editor.stylesTab) {
        if editor.stylesTab && editor.editingStyle == nil { expanded = false }
      }
      .onChange(of: editor.editingDiagram) { if editor.editingDiagram != nil { expanded = false } }
    }
  }

  private var navigation: some View {
    VStack(spacing: 0) {
      if editor.stylesTab {
        Button("Сессии", systemImage: "arrow.left") {
          editor.stylesTab = false
          editor.editingStyle = nil
        }.buttonStyle(.plain).padding(10)
        ScrollView { StyleLibrary(editor: editor) }
      } else {
        SessionLibrary(editor: editor)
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
