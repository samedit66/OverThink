import OverThinkCore
import SwiftUI

extension Editor {
  func accepts(_ id: UUID, kind: String) -> Bool {
    guard let item = project?.subjects[id], let type = UseLink.Kind(rawValue: kind) else {
      return true
    }
    guard let source = connectionSource, let from = project?.subjects[source] else {
      if type == .controlFlow { return item.activity != .final }
      return !item.actor || (type != .include && type != .extend)
    }
    return UseLink.allows(type, from: from, to: item)
  }
  var defaultElement: String {
    switch diagram?.type {
    case .sequence: "participant"
    case .activity: "action"
    case .useCase: "useCase"
    default: "class"
    }
  }
  var elementKinds: [String] {
    switch diagram?.type {
    case .sequence:
      return ["participant", "actor", "boundary", "control", "entity", "database", "queue"]
    case .activity: return ActivityKind.allCases.map(\.rawValue) + ["swimlane"]
    case .useCase: return ["actor", "useCase", "system"]
    default: return ["class", "interface", "enumeration", "package"]
    }
  }
  var connectionKinds: [String] {
    switch diagram?.type {
    case .sequence:
      return [
        "synchronous", "asynchronous", "reply", "self", "create", "destroy", "activate",
        "deactivate", "note",
      ]
    case .activity: return ["controlFlow"]
    case .useCase: return UseLink.Kind.allCases.filter { $0 != .controlFlow }.map(\.rawValue)
    default: return Relation.Kind.allCases.map(\.rawValue)
    }
  }
  func begin(_ kind: String, at point: CGPoint? = nil, size: CGSize? = nil) {
    guard !readOnly, elementKinds.contains(kind) || kind == "Note" else { return }
    connectionTool = nil
    selection = nil
    let draft = Creation(kind: kind, point: point, size: size)
    if point == nil {
      placement = kind
      return
    }
    inlineName = ""
    creation = draft
    if ActivityKind(rawValue: kind)?.hasTitle == false {
      inlineName = localized(kind)
      finishCreation()
    }
  }
  func finishCreation() {
    guard let creation, let current, let project else { return }
    self.creation = nil
    let name = inlineName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    attempt {
      let next: Project
      if creation.kind == "Note" {
        next = try project.addingNote(name, in: current, at: creation.point)
      } else if let area = creation.captureArea {
        next = try project.framing(
          Container(
            id: UUID(), name: name, x: area.minX, y: area.minY, width: area.width,
            height: area.height),
          in: current)
      } else {
        next = try project.adding(name, kind: creation.kind, in: current, at: creation.point)
      }
      try apply(next)
      if creation.kind == "Note" {
        selection = nil
        selectedNote = diagram?.notes?.last?.id
      } else {
        selection = creation.isContainer ? diagram?.containers?.last?.id : elements.last?.id
      }
      if creation.point == nil { fit() }
    }
  }
}

struct Creation {
  let kind: String
  let point: CGPoint?
  let size: CGSize?
  var captureArea: CGRect? {
    guard isContainer, let point else { return nil }
    return CGRect(origin: point, size: size ?? Container.defaultSize)
  }
  var isContainer: Bool { kind == "swimlane" || kind == "system" || kind == "package" }
}

struct ToolGrid: View {
  let editor: Editor
  let vertical: Bool
  let canvas: CGRect
  let dragging: GestureState<Creation?>
  @State private var hovered: String?

  var body: some View {
    let layout =
      vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
    let kind = editor.defaultElement
    let link = editor.connectionKinds.first ?? "association"
    layout {
      tool(kind, active: activeElement != nil) {
        if activeElement == nil {
          editor.begin(kind)
        } else {
          editor.placement = nil
          editor.creation = nil
        }
      } label: {
        Image(systemName: "rectangle.split.1x2")
      }
      .contextMenu {
        ForEach(editor.elementKinds + ["Note"], id: \.self) { value in
          Button(localized(value)) { editor.begin(value) }
        }
      }
      .help("Добавить элемент · другие типы по правому щелчку")
      .simultaneousGesture(
        DragGesture(minimumDistance: 5, coordinateSpace: .global)
          .updating(dragging) { value, draft, _ in
            draft = dropPoint(value.location).map { Creation(kind: kind, point: $0, size: nil) }
          }
          .onEnded { value in
            if let point = dropPoint(value.location) { editor.begin(kind, at: point) }
          })
      tool(link, active: editor.connectionTool != nil) {
        editor.connectionTool = editor.connectionTool == nil ? link : nil
      } label: {
        Image(systemName: "arrow.up.right")
      }
      .contextMenu {
        ForEach(editor.connectionKinds, id: \.self) { value in
          Button(localized(value)) { editor.connectionTool = value }
        }
      }.help("Соединить · другие связи по правому щелчку")
      tool("Комментарий", active: false) {
        if editor.library != nil {
          if let target = editor.selection ?? editor.selectedNote ?? editor.selectedConnection
            ?? editor.current
          {
            editor.openComment(target)
          }
        } else {
          editor.begin("Note")
        }
      } label: {
        Image(systemName: "text.bubble")
      }
      .accessibilityLabel(editor.library == nil ? "Заметка" : "Комментарий")
      tool(localized("Undo"), active: false) {
        editor.undoManager?.undo()
      } label: {
        Image(systemName: "arrow.uturn.backward")
      }
    }.padding(4).background(Brand.paper, in: RoundedRectangle(cornerRadius: 11))
      .overlay { RoundedRectangle(cornerRadius: 11).stroke(Brand.line) }
      .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
      .onChange(of: editor.current) { hovered = nil }
  }

  private func dropPoint(_ location: CGPoint) -> CGPoint? {
    guard canvas.contains(location) else { return nil }
    return CGPoint(
      x: (location.x - canvas.minX - editor.offset.width) / editor.zoom,
      y: (location.y - canvas.minY - editor.offset.height) / editor.zoom)
  }

  private var activeElement: String? {
    editor.placement ?? editor.creation?.kind
  }

  private func tool(
    _ kind: String, active: Bool, action: @escaping () -> Void,
    @ViewBuilder label: () -> some View
  ) -> some View {
    Button {
      hovered = nil
      action()
    } label: {
      label().font(.system(size: 15)).frame(width: vertical ? 32 : 40, height: vertical ? 40 : 32)
        .background(
          Brand.violet.opacity(active || hovered == kind ? 0.2 : 0),
          in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(active ? Brand.violet : Brand.ink)
      .onHover { inside in
        if inside { hovered = kind } else if hovered == kind { hovered = nil }
      }
      .anchorPreference(key: HoveredTool.self, value: .bounds) { bounds in
        hovered == kind
          ? HoveredTool(
            title: kind == editor.defaultElement
              ? "Добавить · правый щелчок для выбора типа"
              : kind == editor.connectionKinds.first
                ? "Соединить · правый щелчок для выбора связи"
                : kind == "Комментарий" && editor.library == nil ? "Заметка" : localized(kind),
            bounds: bounds) : nil
      }
      .accessibilityLabel(localized(kind))
      .accessibilityAddTraits(active ? .isSelected : [])
  }
}
