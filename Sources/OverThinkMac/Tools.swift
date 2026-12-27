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
  var connectionTools: [String] {
    diagram?.type == .sequence ? connectionKinds : []
  }
  func targetKind(from source: UUID, to target: UUID) -> String? {
    switch diagram?.type {
    case .class: return Relation.Kind.directedAssociation.rawValue
    case .activity, .useCase: return project?.linkKinds(from: source, to: target).first?.rawValue
    default: return nil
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

  private static let icons = [
    "initial": "circle.fill", "final": "smallcircle.filled.circle", "action": "rectangle",
    "decision": "diamond", "merge": "arrow.triangle.merge", "timeEvent": "hourglass",
    "fork": "arrow.triangle.branch", "join": "arrow.triangle.pull",
    "swimlane": "rectangle.split.3x1",
    "interface": "circle",
    "enumeration": "list.number", "package": "folder", "actor": "figure.stand", "useCase": "oval",
    "system": "rectangle.dashed", "Note": "note.text", "database": "cylinder",
    "queue": "square.stack", "control": "gearshape", "entity": "person.text.rectangle",
    "boundary": "rectangle.leftthird.inset.filled",
  ]
  var body: some View {
    let axis: Axis.Set = vertical ? .vertical : .horizontal
    ViewThatFits(in: axis) {
      buttons.fixedSize()
      ScrollView(axis) { buttons.fixedSize() }
        .frame(width: vertical ? 32 : nil, height: vertical ? nil : 32)
        .onScrollPhaseChange { _, _ in hovered = nil }
    }
    .padding(4).background(Brand.paper, in: RoundedRectangle(cornerRadius: 11))
    .overlay { RoundedRectangle(cornerRadius: 11).stroke(Brand.line) }
    .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
    .onChange(of: editor.current) { hovered = nil }
    .onChange(of: vertical) { hovered = nil }
  }

  private var separator: some View {
    Rectangle().fill(Brand.line).frame(width: vertical ? 20 : 1, height: vertical ? 1 : 20).padding(
      4)
  }

  private var namedElements: Bool {
    !vertical && (editor.diagram?.type == .class || editor.diagram?.type == .useCase)
  }

  private var buttons: some View {
    let layout =
      vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
    return layout {
      ForEach(editor.elementKinds + ["Note"], id: \.self) { kind in
        tool(kind, active: activeElement == kind) {
          if activeElement == kind { editor.placement = nil } else { editor.begin(kind) }
        } label: {
          if editor.diagram?.type != .sequence {
            HStack(spacing: 6) {
              if editor.diagram?.type == .class, let type = Classifier.Kind(rawValue: kind) {
                Text(String(kind.prefix(1)).uppercased())
                  .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                  .frame(width: 17, height: 17)
                  .background(
                    Color(nsColor: NSColor(rgb: ClassHeader.standard(type).rawValue)),
                    in: RoundedRectangle(cornerRadius: 5))
              } else {
                Image(systemName: Self.icons[kind] ?? "rectangle")
              }
              if namedElements { Text(localized(kind)).font(.system(size: 12)) }
            }
          } else {
            Image(systemName: Self.icons[kind] ?? "rectangle")
          }
        }.simultaneousGesture(
          DragGesture(minimumDistance: 5, coordinateSpace: .global)
            .updating(dragging) { value, draft, _ in
              draft = dropPoint(value.location).map { Creation(kind: kind, point: $0, size: nil) }
            }
            .onEnded { value in
              if let point = dropPoint(value.location) { editor.begin(kind, at: point) }
            })
      }
      if !editor.connectionTools.isEmpty {
        separator
        ForEach(editor.connectionTools, id: \.self) { kind in
          tool(kind, active: editor.connectionTool == kind) {
            editor.connectionTool = editor.connectionTool == kind ? nil : kind
          } label: {
            LinkIcon(kind: kind)
          }
        }
        separator
        if editor.library != nil {
          tool("Комментарий", active: false) {
            if let target = editor.selection ?? editor.selectedNote ?? editor.selectedConnection
              ?? editor.current
            {
              editor.openComment(target)
            }
          } label: {
            Image(systemName: "text.bubble")
          }
        }
        tool("Отменить правку", active: false) {
          editor.undoManager?.undo()
        } label: {
          Image(systemName: "arrow.uturn.backward")
        }
      }
    }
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
      let named = namedElements
      label().font(.system(size: 15)).padding(.horizontal, named ? 9 : 0)
        .frame(width: named ? nil : 32, height: 32)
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
        hovered == kind ? HoveredTool(title: localized(kind), bounds: bounds) : nil
      }
      .accessibilityLabel(localized(kind))
      .accessibilityAddTraits(active ? .isSelected : [])
  }
}

struct LinkIcon: View {
  let kind: String
  var body: some View {
    switch kind {
    case "self": Image(systemName: "arrow.turn.down.left")
    case "activate": Image(systemName: "rectangle.portrait")
    case "deactivate": Image(systemName: "rectangle.portrait.slash")
    case "create": Image(systemName: "plus.rectangle")
    case "destroy": Image(systemName: "xmark")
    case "note": Image(systemName: "text.bubble.fill")
    default:
      Canvas { context, _ in
        let diamond = ["aggregation", "composition"].contains(kind)
        let triangle = ["generalization", "realization", "synchronous"].contains(kind)
        let dashed = ["realization", "dependency", "include", "extend", "reply"].contains(kind)
        let line = Path { p in
          p.move(to: CGPoint(x: diamond ? 11 : 1, y: 8))
          p.addLine(to: CGPoint(x: triangle ? 17 : 25, y: 8))
        }
        context.stroke(
          line, with: .foreground, style: StrokeStyle(lineWidth: 1.5, dash: dashed ? [4, 2] : []))
        guard kind != "association" else { return }
        let head = Path { p in
          if diamond {
            p.addLines([
              CGPoint(x: 1, y: 8), CGPoint(x: 6, y: 4), CGPoint(x: 11, y: 8), CGPoint(x: 6, y: 12),
            ])
          } else {
            p.addLines([CGPoint(x: 17, y: 3), CGPoint(x: 25, y: 8), CGPoint(x: 17, y: 13)])
          }
          if triangle || diamond { p.closeSubpath() }
        }
        if kind == "composition" || kind == "synchronous" { context.fill(head, with: .foreground) }
        context.stroke(head, with: .foreground, lineWidth: 1.4)
      }.frame(width: 27, height: 16)
        .overlay(alignment: .topLeading) {
          if kind == "include" || kind == "extend" {
            Text(kind == "include" ? "inc" : "ext").font(.system(size: 9, weight: .medium)).offset(
              y: -5)
          }
        }
    }
  }
}
