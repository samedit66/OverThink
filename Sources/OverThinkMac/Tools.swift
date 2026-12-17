import OverThinkCore
import SwiftUI

extension Editor {
  func accepts(_ id: UUID, kind: String) -> Bool {
    guard let item = project?.subjects[id], let type = UseLink.Kind(rawValue: kind) else {
      return true
    }
    guard let source = connectionSource, let from = project?.subjects[source] else {
      return !item.actor || (type != .include && type != .extend)
    }
    return UseLink.allows(type, from: from, to: item)
  }
  var elementKinds: [String] {
    switch diagram?.type {
    case .sequence:
      return ["participant", "actor", "boundary", "control", "entity", "database", "queue"]
    case .useCase: return ["actor", "useCase", "system"]
    default: return ["class", "abstract", "interface", "enumeration", "package"]
    }
  }
  var connectionKinds: [String] {
    switch diagram?.type {
    case .sequence:
      return [
        "synchronous", "asynchronous", "reply", "self", "create", "destroy", "activate",
        "deactivate", "note",
      ]
    case .useCase: return UseLink.Kind.allCases.map(\.rawValue)
    default: return Relation.Kind.allCases.map(\.rawValue)
    }
  }
  func begin(_ kind: String, at point: CGPoint? = nil, size: CGSize? = nil) {
    guard !readOnly, elementKinds.contains(kind) || kind == "Note" else { return }
    connectionTool = nil
    selection = nil
    if point == nil && layoutMode != .automatic {
      placement = .tool(kind)
      return
    }
    if kind == "Note" {
      pending = point
      action = "Note"
      return
    }
    inlineName = ""
    creation = Creation(kind: kind, point: point, size: size)
  }
  func finishCreation() {
    guard let creation, let current, let project else { return }
    self.creation = nil
    let name = inlineName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    attempt {
      let container = ["system", "package"].contains(creation.kind)
      let next: Project
      if container, let size = creation.size, let p = creation.point {
        next = try project.framing(
          Container(id: UUID(), name: name, x: p.x, y: p.y, width: size.width, height: size.height),
          in: current)
      } else {
        next = try project.adding(name, kind: creation.kind, in: current, at: creation.point)
      }
      try apply(next)
      selection = container ? diagram?.containers?.last?.id : elements.last?.id
      if creation.point == nil { fit() }
    }
  }
}

struct Creation {
  let kind: String
  let point: CGPoint?
  let size: CGSize?
}

struct ToolGrid: View {
  let editor: Editor
  let icons = [
    "class": "rectangle.split.1x2", "abstract": "textformat.abc", "interface": "circle",
    "enumeration": "list.number", "package": "folder", "actor": "figure.stand", "useCase": "oval",
    "system": "rectangle.dashed", "Note": "note.text", "database": "cylinder",
    "queue": "square.stack", "control": "gearshape", "entity": "person.text.rectangle",
    "boundary": "rectangle.leftthird.inset.filled",
  ]
  var body: some View {
    Text(localized("Elements")).font(.headline)
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
      ForEach(editor.elementKinds + ["Note"], id: \.self) { kind in
        Button {
          editor.begin(kind)
        } label: {
          VStack(spacing: 6) {
            Image(systemName: icons[kind] ?? "rectangle").font(.title2).foregroundStyle(
              Brand.violet)
            Text(localized(kind)).font(.caption).lineLimit(2).multilineTextAlignment(.center)
          }.frame(maxWidth: .infinity, minHeight: 66).background(
            .quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 9)
          ).contentShape(Rectangle())
        }.buttonStyle(.plain).draggable("overthink-tool:" + kind)
      }
    }
    Divider()
    Text(localized(editor.diagram?.type == .sequence ? "Messages" : "Relations")).font(.headline)
    ForEach(editor.connectionKinds, id: \.self) { kind in
      Button {
        editor.connectionTool = kind
      } label: {
        Label(
          localized(kind),
          systemImage: kind == "association"
            ? "minus" : kind == "generalization" ? "arrowtriangle.right" : "arrow.right"
        ).frame(maxWidth: .infinity, alignment: .leading).padding(5).background(
          editor.connectionTool == kind ? Brand.violet.opacity(0.15) : Color.clear,
          in: RoundedRectangle(cornerRadius: 5)
        ).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
  }
}
