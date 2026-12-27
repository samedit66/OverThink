import OverThinkCore
import SwiftUI

struct MenuEdge {
  let id, from, to: UUID
  let kind: String
  let choices: [String]
  let canReverse: Bool
  let relation: Relation?
  let link: UseLink?

  init?(_ id: UUID, project: Project, diagram: Diagram) {
    guard diagram.relations.contains(id) else { return nil }
    self.id = id
    if diagram.type == .class,
      let edge = project.document.model.relations.first(where: { $0.id == id })
    {
      relation = edge
      link = nil
      from = edge.from
      to = edge.to
      kind = edge.kind.rawValue
      choices = Self.classKinds.map(\.rawValue)
      canReverse = true
    } else if let edge = project.links[id] {
      link = edge
      relation = nil
      from = edge.from
      to = edge.to
      kind = edge.kind.rawValue
      choices = project.linkKinds(from: from, to: to, excluding: id).map(\.rawValue)
      canReverse = project.linkKinds(from: to, to: from, excluding: id).contains(edge.kind)
    } else {
      return nil
    }
  }

  func changingKind(_ raw: String, in diagram: UUID, project: Project) throws -> Project {
    guard choices.contains(raw), raw != kind else { return project }
    if relation != nil, let next = Relation.Kind(rawValue: raw) {
      return try project.changingClassArrow(id, in: diagram) { $0.kind = next }
    }
    guard var edge = project.links[id], let next = UseLink.Kind(rawValue: raw) else {
      return project
    }
    edge.kind = next
    edge.point = nil
    edge.condition = nil
    edge.showCondition = nil
    return try project.updating(edge)
  }

  static let classKinds: [Relation.Kind] = [
    .directedAssociation, .association, .dependency, .generalization, .realization,
    .aggregation, .composition,
  ]
}

struct ArrowMenu: View {
  let editor: Editor
  let diagram: Diagram
  let edge: MenuEdge
  let anchor: CGPoint
  @AppStorage("toolPosition") private var position = ToolPosition.top
  @State private var hovered: String?
  @State private var expanded = false
  @State private var size = CGSize(width: 310, height: 118)

  var body: some View {
    let area = availableArea
    let origin = Self.origin(near: screen(anchor), size: size, within: area, avoiding: endpoints)
    VStack(spacing: 5) {
      HStack(spacing: 6) {
        Text(editor.elements.first(where: { $0.id == edge.from })?.name ?? "").truncationMode(
          .middle)
        Image(systemName: "arrow.right").font(.system(size: 10))
        Text(editor.elements.first(where: { $0.id == edge.to })?.name ?? "").truncationMode(.middle)
        Spacer(minLength: 0)
        action("xmark", "Close") { editor.selectedConnection = nil }
      }.foregroundStyle(Brand.sub).padding(.leading, 5)
      if edge.choices.count > 1 {
        HStack(spacing: 2) {
          ForEach(edge.choices, id: \.self) { kind in
            let selected = kind == edge.kind
            Button {
              if !selected {
                editor.edit { try edge.changingKind(kind, in: diagram.id, project: $0) }
              }
            } label: {
              HStack(spacing: 3) {
                LinkIcon(kind: ["include", "extend"].contains(kind) ? "dependency" : kind)
                if edge.relation == nil {
                  Text(kind == "generalization" ? localized(kind) : kind).font(.system(size: 11))
                    .minimumScaleFactor(0.75)
                }
              }.frame(maxWidth: .infinity).frame(height: 34)
                .foregroundStyle(selected || hovered == kind ? Brand.violet : Brand.ink)
                .background(
                  selected ? Brand.wash : hovered == kind ? Brand.side : .clear,
                  in: RoundedRectangle(cornerRadius: 7)
                )
                .overlay {
                  RoundedRectangle(cornerRadius: 7).stroke(
                    selected ? Brand.violet.opacity(0.35) : .clear)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(localized(kind))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .onHover { inside in
              if inside { hovered = kind } else if hovered == kind { hovered = nil }
            }
          }
        }
      }
      if let link = edge.link, link.kind == .controlFlow || link.kind == .extend {
        HStack {
          Text(localized("Condition"))
          CaptionField(
            editor: editor, id: edge.id, diagram: diagram.id, title: link.condition ?? "",
            condition: true
          )
          .textFieldStyle(.roundedBorder)
        }.padding(.horizontal, 4)
      }
      Divider()
      HStack(spacing: 3) {
        Text(localized(hovered ?? edge.kind)).fontWeight(.medium)
          .minimumScaleFactor(0.8).padding(.leading, 5)
        Spacer(minLength: 0)
        if edge.canReverse {
          action("arrow.left.arrow.right", "Reverse") { editor.reverse(edge.id) }
        }
        action("slider.horizontal.3", "Appearance", selected: expanded) { expanded.toggle() }
        action("trash", "Remove from Diagram") { editor.removeConnection(edge.id) }
      }
      if expanded {
        Divider()
        ViewThatFits(in: .vertical) {
          details.fixedSize(horizontal: false, vertical: true)
          ScrollView { details }
        }
      }
    }
    .font(.system(size: 12)).lineLimit(1).buttonStyle(.plain)
    .foregroundStyle(Brand.ink).padding(8)
    .frame(width: min(310, area.width)).frame(maxHeight: area.height, alignment: .top).fixedSize(
      horizontal: false, vertical: true
    )
    .background(Brand.paper, in: RoundedRectangle(cornerRadius: 12))
    .overlay { RoundedRectangle(cornerRadius: 12).stroke(Brand.line) }
    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    .onGeometryChange(for: CGSize.self) {
      $0.size
    } action: {
      size = $0
    }
    .offset(x: origin.x, y: origin.y)
  }

  private func action(
    _ symbol: String, _ key: String, selected: Bool = false,
    perform: @escaping () -> Void
  ) -> some View {
    Button(action: perform) {
      Image(systemName: symbol).frame(width: 28, height: 27)
        .foregroundStyle(selected ? Brand.violet : Brand.ink)
        .background(selected ? Brand.wash : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }.help(localized(key)).accessibilityLabel(localized(key))
  }

  private var details: some View {
    let route = diagram.route(edge.id)
    return VStack(spacing: 8) {
      HStack {
        Text(localized("Routing"))
        Spacer()
        Text(localized(editor.routing(edge.id, in: diagram).rawValue)).foregroundStyle(Brand.sub)
        RoutePicker(editor: editor, id: edge.id, diagram: diagram)
      }
      HStack {
        Text(localized("Label"))
        CaptionField(
          editor: editor, id: edge.id, diagram: diagram.id, title: route.label?.title ?? ""
        )
        .textFieldStyle(.roundedBorder)
      }
      if let relation = edge.relation {
        HStack {
          multiplicity(relation, source: true)
          multiplicity(relation, source: false)
        }
      }
      HStack(spacing: 9) {
        let stroke =
          route.overrides?.stroke
          ?? editor.project?.appearanceBase(for: edge.id, in: diagram).stroke
        ForEach(["#65657A", "#6843CC", "#3885CC", "#19A087", "#D68B37", "#D45472"], id: \.self) {
          color in
          Button {
            editor.edit {
              try $0.changingRoute(edge.id, in: diagram.id) {
                var style = $0.overrides ?? Style()
                style.stroke = color
                $0.overrides = style
              }
            }
          } label: {
            Circle().fill(Color(nsColor: NSColor(rgb: color))).frame(width: 17, height: 17)
              .overlay {
                if stroke?.uppercased() == color {
                  Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                }
              }
              .padding(3).overlay { Circle().stroke(Brand.line) }
          }.accessibilityLabel(localized("Stroke") + " " + color)
        }
        Spacer()
        action("ellipsis", "Properties…") { editor.properties = .relation(edge.id) }
      }
    }.controlSize(.small).padding(.horizontal, 4).padding(.vertical, 3)
  }

  private func multiplicity(_ relation: Relation, source: Bool) -> some View {
    let value = (source ? relation.fromEnd : relation.toEnd)?.multiplicity ?? ""
    let choices = ["", "1", "0..1", "0..*", "1..*", "*"]
    return Picker(
      localized(source ? "Source" : "Target"),
      selection: Binding(
        get: { value },
        set: { next in
          if next != value {
            editor.edit {
              try $0.changingClassArrow(edge.id, in: diagram.id) {
                $0.setMultiplicity(next.isEmpty ? nil : next, source: source)
              }
            }
          }
        })
    ) {
      ForEach(choices.contains(value) ? choices : choices + [value], id: \.self) {
        Text($0.isEmpty ? "—" : $0).tag($0)
      }
    }.pickerStyle(.menu).buttonStyle(.bordered).frame(maxWidth: .infinity)
      .help(localized("Multiplicity"))
  }

  private func screen(_ p: CGPoint) -> CGPoint {
    CGPoint(x: p.x * editor.zoom + editor.offset.width, y: p.y * editor.zoom + editor.offset.height)
  }

  private var endpoints: [CGRect] {
    [edge.from, edge.to].compactMap { id in
      guard let rect = editor.preview?.frames[id] else { return nil }
      return CGRect(
        origin: screen(rect.origin),
        size: CGSize(
          width: rect.width * editor.zoom,
          height: rect.height * editor.zoom)
      ).insetBy(dx: -6, dy: -6)
    }
  }

  private var availableArea: CGRect {
    let viewport = editor.viewport
    let horizontal = position.vertical ? 72.0 : 16.0
    let vertical = position.vertical ? 16.0 : 72.0
    return CGRect(
      x: position == .left ? 64 : 8, y: position == .top ? 64 : 8,
      width: max(1, viewport.width - horizontal), height: max(1, viewport.height - vertical))
  }

  static func origin(
    near point: CGPoint, size: CGSize, within area: CGRect, avoiding nodes: [CGRect]
  ) -> CGPoint {
    let dx = size.width / 2 + 18
    let dy = size.height / 2 + 18
    let offsets = [
      CGPoint(x: 0, y: -dy), CGPoint(x: 0, y: dy), CGPoint(x: dx, y: 0), CGPoint(x: -dx, y: 0),
    ]
    var best = area.origin
    var bestCost = CGFloat.infinity
    for offset in offsets {
      let x = point.x + offset.x - size.width / 2
      let y = point.y + offset.y - size.height / 2
      let frame = CGRect(
        x: max(area.minX, min(area.maxX - size.width, x)),
        y: max(area.minY, min(area.maxY - size.height, y)), width: size.width, height: size.height)
      var cost = hypot(frame.midX - point.x, frame.midY - point.y)
      for obstacle in nodes {
        let overlap = frame.intersection(obstacle)
        cost += overlap.width * overlap.height
      }
      // Prefer the gap between classes over hiding an entire endpoint on a small canvas.
      if frame.contains(point) { cost += size.width * 12 }
      if cost < bestCost {
        best = frame.origin
        bestCost = cost
      }
    }
    return best
  }
}
