import OverThinkCore
import SwiftUI

extension Editor {
  func routing(_ id: UUID, in diagram: Diagram) -> Routing {
    if let mode = diagram.route(id).routing { return mode }
    let base = project?.appearanceBase(for: id, in: diagram) ?? Style()
    return diagram.appearance(id)?.local.over(base).arrow?.routing ?? .auto
  }

  func setRouting(_ mode: Routing, for id: UUID, in diagram: Diagram) {
    edit { try $0.changingRoute(id, in: diagram.id) { $0.routing = mode } }
  }
}

private struct RouteIcon: View {
  let mode: Routing
  var body: some View {
    if mode == .auto {
      Image(systemName: "wand.and.stars").frame(width: 34, height: 20)
    } else {
      Path { $0.addLines(mode.sample) }.stroke(
        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
      )
      .frame(width: 34, height: 20)
    }
  }
}

struct RoutePicker: View {
  let editor: Editor
  let id: UUID
  let diagram: Diagram
  @State private var open = false
  @State private var hovered: Routing?
  var body: some View {
    let current = editor.routing(id, in: diagram)
    Button {
      open = true
    } label: {
      RouteIcon(mode: current)
    }
    .help(localized("Routing") + " · " + localized(current.rawValue))
    .popover(isPresented: $open) {
      VStack(spacing: 2) {
        ForEach(Routing.allCases, id: \.self) { mode in
          Button {
            editor.routePreview = nil
            open = false
            if mode != current { editor.setRouting(mode, for: id, in: diagram) }
          } label: {
            HStack {
              Image(systemName: "checkmark").opacity(mode == current ? 1 : 0)
              RouteIcon(mode: mode)
              Text(localized(mode.rawValue))
              Spacer()
            }.padding(5).contentShape(Rectangle())
              .background(
                hovered == mode ? Color.accentColor.opacity(0.2) : .clear,
                in: RoundedRectangle(cornerRadius: 5))
          }.buttonStyle(.plain).onHover { inside in
            if inside {
              hovered = mode
              if let project = editor.project,
                let next = try? project.changingRoute(id, in: diagram.id, { $0.routing = mode }),
                let view = next.diagrams.first(where: { $0.id == diagram.id })
              {
                editor.routePreview = try? OverThinkCore.Preview(
                  project: next, diagram: view, palette: editor.canvasPalette)
              }
            } else if hovered == mode {
              hovered = nil
              editor.routePreview = nil
            }
          }
        }
      }.frame(width: 210).padding(6).onExitCommand { open = false }
        .onDisappear {
          editor.routePreview = nil
          hovered = nil
        }
    }
  }
}
