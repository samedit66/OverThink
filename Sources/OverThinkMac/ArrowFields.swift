import OverThinkCore
import SwiftUI

extension Editor {
  func reverse(_ id: UUID) {
    guard let diagram, let pair = project?.endpoints(id, in: diagram) else { return }
    edit { try $0.reconnecting(id, in: diagram.id, from: pair.1, to: pair.0, reverse: true) }
  }
  func resetRoute(_ id: UUID) {
    guard let current else { return }
    edit {
      try $0.changingRoute(id, in: current) { r in
        r.points = []
        r.source = nil
        r.target = nil
        r.routing = nil
      }
    }
  }
}

struct ArrowSample: View {
  let style: Style
  var kind: Relation.Kind = .directedAssociation
  var solid = false
  var body: some View {
    Canvas { context, size in
      context.withCGContext { style.drawArrow(in: $0, size: size, kind: kind, solid: solid) }
    }.frame(height: 34).background(.white, in: RoundedRectangle(cornerRadius: 6))
  }
}

extension ArrowHead {
  var symbol: String {
    switch self {
    case .plain: "───"
    case .open: "───›"
    case .filled: "──▶"
    case .triangle: "──▷"
    case .diamond: "──◇"
    case .solidDiamond: "──◆"
    case .circle: "──○"
    case .dot: "──●"
    case .cross: "──×"
    case .bar: "──│"
    }
  }
}

struct ArrowFields: View {
  let editor: Editor
  let value: Style
  let base: Style
  let id: UUID?
  let update: (Style, Bool) -> Void
  var shown: Style { value.over(base) }
  var event: SequenceDiagram.Event? {
    editor.diagram?.sequence?.orderedEvents.first { $0.id == id }
  }
  var kind: Relation.Kind {
    if let id {
      if let edge = editor.project?.document.model.relations.first(where: { $0.id == id }) {
        return edge.kind
      }
      if let link = editor.project?.links[id] {
        return link.kind == .generalization
          ? .generalization : link.kind == .association ? .association : .dependency
      }
      if event?.kind == .reply || event?.kind == .create { return .dependency }
    }
    return .directedAssociation
  }
  var solid: Bool { event?.kind == .synchronous || event?.kind == .self }
  var active: ArrowStyle {
    var spec = (shown.arrow ?? ArrowStyle()).resolved(kind, solid: solid)
    if let id, let manual = editor.diagram?.route(id).routing { spec.routing = manual }
    return spec
  }
  func change<T>(_ key: WritableKeyPath<ArrowStyle, T?>, _ field: T?, commit: Bool = true) {
    var next = value
    var spec = next.arrow ?? ArrowStyle()
    spec[keyPath: key] = field
    next.arrow = spec
    update(next, commit)
  }
  func bind<T>(_ key: WritableKeyPath<ArrowStyle, T?>, _ fallback: T) -> Binding<T> {
    Binding(get: { active[keyPath: key] ?? fallback }, set: { change(key, $0) })
  }
  var body: some View {
    ArrowSample(style: shown, kind: kind, solid: solid)
    Picker("", selection: bind(\.free, false)) {
      Text("UML").tag(false)
      Text(localized("Free")).tag(true)
    }.labelsHidden().pickerStyle(.segmented)
    if active.free == true {
      Text(localized("Appearance may differ from UML")).foregroundStyle(.secondary).font(.caption)
      let patterns = Picker(localized("Pattern"), selection: bind(\.pattern, .solid)) {
        ForEach(LinePattern.allCases, id: \.self) { pattern in
          Text(
            ["solid": "━━━━", "dashed": "┄┄┄┄", "dotted": "·······", "dashDot": "━·━·━"][
              pattern.rawValue] ?? ""
          ).tag(pattern).help(localized(pattern.rawValue))
        }
      }
      ViewThatFits(in: .horizontal) {
        patterns.pickerStyle(.segmented).fixedSize()
        patterns.pickerStyle(.menu)
      }
    }
    if active.pattern != .solid {
      if active.pattern != .dotted { number("Dash", \.dash, 6) }
      number("Spacing", \.spacing, 4)
    }
    if event == nil {
      Picker(localized("Routing"), selection: bind(\.routing, .auto)) {
        ForEach(Routing.allCases, id: \.self) { Text(localized($0.rawValue)).tag($0) }
      }
      if active.routing == .rounded || active.routing == nil || active.routing == .auto {
        number("Corner radius", \.radius, 7)
      }
    }
    DisclosureGroup(localized("Arrowheads")) {
      VStack(alignment: .leading, spacing: 9) {
        head("Start", \.start)
        head("End", \.end)
        number("Length", \.length, 12)
        number("Width", \.width, 12)
        headColor("Stroke", \.headStroke)
        headColor("Fill", \.headFill)
      }.padding(.top, 6)
    }
  }
  func number(_ title: String, _ key: WritableKeyPath<ArrowStyle, Double?>, _ defaultValue: Double)
    -> some View
  {
    Stepper(value: bind(key, defaultValue), in: 1...96, step: 1) {
      InspectorRow(title: localized(title)) {
        Text(active[keyPath: key] ?? defaultValue, format: .number).monospacedDigit()
      }
    }
  }
  func head(_ title: String, _ key: WritableKeyPath<ArrowStyle, ArrowHead?>) -> some View {
    Picker(localized(title), selection: bind(key, .plain)) {
      ForEach(ArrowHead.allCases, id: \.self) { type in
        Text(type.symbol + "  " + localized(type.rawValue)).tag(type)
      }
    }.disabled(active.free != true)
  }
  func headColor(_ title: String, _ key: WritableKeyPath<ArrowStyle, String?>) -> some View {
    InspectorRow(title: localized(title)) {
      HexControl(
        editor: editor, title: localized(title),
        color: active[keyPath: key] ?? active.headStroke ?? shown.stroke ?? "#19171E"
      ) { hex, commit in change(key, hex, commit: commit) }
      Button {
        change(key, nil)
      } label: {
        Image(systemName: "arrow.counterclockwise")
      }.buttonStyle(.plain)
    }
  }
}

struct ArrowPlacement: View {
  let editor: Editor
  let diagram: Diagram
  let id: UUID
  var route: Route { diagram.route(id) }
  var label: ArrowLabel {
    diagram.sequence?.orderedEvents.first { $0.id == id }?.label ?? route.label ?? ArrowLabel()
  }
  func setting<T>(_ key: WritableKeyPath<ArrowLabel, T?>, _ fallback: T) -> Binding<T> {
    Binding(
      get: { label[keyPath: key] ?? fallback },
      set: { newValue in
        editor.edit { try $0.changingLabel(id, in: diagram.id) { $0[keyPath: key] = newValue } }
      })
  }
  var body: some View {
    Button(localized("Reverse"), systemImage: "arrow.left.arrow.right") { editor.reverse(id) }
    DisclosureGroup(localized("Labels")) {
      VStack(alignment: .leading, spacing: 9) {
        if diagram.type != .sequence {
          CaptionField(editor: editor, id: id, diagram: diagram.id, title: label.title ?? "")
        }
        Picker(localized("Position"), selection: setting(\.position, 0.5)) {
          Text(localized("Start")).tag(0.2)
          Text(localized("Center")).tag(0.5)
          Text(localized("End")).tag(0.8)
        }.labelsHidden().pickerStyle(.segmented)
        Picker(
          localized("Offset"), selection: setting(\.offset, diagram.type == .sequence ? -15 : 0)
        ) {
          Text(localized("Above")).tag(-15.0)
          Text(localized("On line")).tag(0.0)
          Text(localized("Below")).tag(15.0)
        }.labelsHidden().pickerStyle(.segmented)
        Stepper(
          localized("Size") + " "
            + String(Int(label.size ?? (diagram.type == .sequence ? 14 : 13))),
          value: setting(\.size, diagram.type == .sequence ? 14 : 13), in: 6...96)
        Toggle(localized("Background"), isOn: setting(\.background, diagram.type != .sequence))
        Toggle(localized("Along line"), isOn: setting(\.aligned, false))
        Button(localized("Reset position")) {
          editor.edit {
            try $0.changingLabel(id, in: diagram.id) {
              $0.dx = nil
              $0.dy = nil
              $0.position = nil
              $0.offset = nil
            }
          }
        }
      }.padding(.top, 6)
    }
    if diagram.type != .sequence {
      DisclosureGroup(localized("Anchors")) {
        anchor("Start", \.source)
        anchor("End", \.target)
        Button(localized("Reset route")) { editor.resetRoute(id) }
      }
      Picker(
        localized("Crossings"),
        selection: Binding(
          get: { diagram.crossings ?? .normal },
          set: { mode in editor.edit { try $0.crossings(mode, in: diagram.id) } })
      ) {
        ForEach(Crossings.allCases, id: \.self) { Text(localized($0.rawValue)).tag($0) }
      }
    }
  }
  @ViewBuilder func anchor(_ title: String, _ key: WritableKeyPath<Route, OverThinkCore.Anchor?>)
    -> some View
  {
    Picker(
      localized(title),
      selection: Binding(
        get: { route[keyPath: key]?.side },
        set: { side in
          editor.edit {
            try $0.changingRoute(id, in: diagram.id) {
              $0[keyPath: key] = side.map { OverThinkCore.Anchor($0) }
            }
          }
        })
    ) {
      Text(localized("auto")).tag(Side?.none)
      ForEach(Side.allCases, id: \.self) { Text(localized($0.rawValue)).tag(Optional($0)) }
    }
    if let pin = route[keyPath: key] {
      Stepper(
        "\(Int((pin.fraction ?? 0.5)*100))%",
        value: Binding(
          get: { pin.fraction ?? 0.5 },
          set: { fraction in
            editor.edit {
              try $0.changingRoute(id, in: diagram.id) { $0[keyPath: key]?.fraction = fraction }
            }
          }), in: 0...1, step: 0.05)
    }
  }
}

private struct CaptionField: View {
  let editor: Editor
  let id: UUID
  let diagram: UUID
  let title: String
  @State var input: String?
  var body: some View {
    TextField(localized("Label"), text: Binding(get: { input ?? title }, set: { input = $0 }))
      .onSubmit { save() }.background(CommitOnOutsideClick { save() })
  }
  func save() {
    guard let input else { return }
    self.input = nil
    if input != title {
      editor.edit {
        try $0.captioning(id, in: diagram, title: input)
      }
    }
  }
}

struct ArrowBar: View {
  let editor: Editor
  let id: UUID
  let diagram: Diagram
  let value: Appearance
  @State private var popup = false
  var body: some View {
    let base = editor.project?.appearanceBase(for: id, in: diagram) ?? Style()
    let style = value.local.over(base)
    let color = style.stroke ?? "#19171E"
    HStack(spacing: 8) {
      if diagram.type != .sequence {
        RoutePicker(editor: editor, id: id, diagram: diagram)
      }
      typeMenu
      Button {
        popup = true
      } label: {
        RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: NSColor(rgb: color))).frame(
          width: 22, height: 18)
      }.buttonStyle(.plain).popover(isPresented: $popup) {
        ColorPalette(editor: editor, color: color) { hex, commit in
          var next = value
          next.local.stroke = hex
          editor.changeAppearance(commit: commit) { try $0.applying(next, to: id, in: diagram.id) }
        }
      }
      Menu {
        ForEach([0.5, 1, 1.5, 2, 3, 4, 6], id: \.self) { width in
          Button(width.formatted()) { change { $0.lineWidth = width } }
        }
      } label: {
        Text((style.lineWidth ?? 1.5).formatted())
      }.fixedSize()
      Menu {
        Button("UML") {
          change { style in
            var spec = style.arrow ?? ArrowStyle()
            spec.free = false
            style.arrow = spec
          }
        }
        ForEach(LinePattern.allCases, id: \.self) { pattern in
          Button(localized(pattern.rawValue)) {
            change { style in
              var spec = style.arrow ?? ArrowStyle()
              spec.free = true
              spec.pattern = pattern
              style.arrow = spec
            }
          }
        }
      } label: {
        Image(systemName: "line.diagonal")
      }.fixedSize()
      if canReverse {
        Button {
          editor.reverse(id)
        } label: {
          Image(systemName: "arrow.left.arrow.right")
        }.help(localized("Reverse"))
      }
      Button {
        editor.removeConnection(id)
      } label: {
        Image(systemName: "trash")
      }.help(localized(diagram.type == .sequence ? "Delete" : "Remove from Diagram"))
      Menu {
        if diagram.type != .sequence { Button(localized("Reset route")) { editor.resetRoute(id) } }
        Button(localized("Properties…")) {
          editor.properties = diagram.type == .sequence ? .event(id) : .relation(id)
        }
        Button(localized("Hide toolbar")) {
          UserDefaults.standard.set(false, forKey: "showArrowBar")
        }
      } label: {
        Image(systemName: "ellipsis")
      }.fixedSize()
    }.controlSize(.small).padding(7).background(
      .regularMaterial, in: RoundedRectangle(cornerRadius: 10)
    ).shadow(color: .black.opacity(0.1), radius: 4, y: 2)
  }
  private var canReverse: Bool {
    guard let project = editor.project, let link = project.links[id],
      let from = project.subjects[link.from], let to = project.subjects[link.to]
    else { return true }
    return UseLink.allows(link.kind, from: to, to: from)
  }

  @ViewBuilder private var typeMenu: some View {
    if let project = editor.project {
      if diagram.type == .class,
        let edge = project.document.model.relations.first(where: { $0.id == id })
      {
        kindPicker(edge.kind, choices: Relation.Kind.allCases) { kind in
          editor.edit { project in
            var copy = project.document
            guard let index = copy.model.relations.firstIndex(where: { $0.id == id }) else {
              return project
            }
            copy.model.relations[index].kind = kind
            return try Project(document: copy)
          }
        }
      } else if let link = project.links[id], let from = project.subjects[link.from],
        let to = project.subjects[link.to]
      {
        let choices = UseLink.Kind.allCases.filter { UseLink.allows($0, from: from, to: to) }
        if choices.count > 1 {
          kindPicker(link.kind, choices: choices) { kind in
            var changed = link
            changed.kind = kind
            changed.point = nil
            changed.condition = nil
            editor.edit { try $0.updating(changed) }
          }
        }
      } else if let event = diagram.sequence?.orderedEvents.first(where: { $0.id == id }) {
        let choices: [SequenceDiagram.Event.Kind] = [.synchronous, .asynchronous, .reply]
        if choices.contains(event.kind) {
          kindPicker(event.kind, choices: choices) { kind in
            var changed = event
            changed.kind = kind
            editor.edit { try $0.updatingEvent(changed, in: diagram.id) }
          }
        }
      }
    }
  }

  private func kindPicker<Kind: Hashable & RawRepresentable>(
    _ current: Kind, choices: [Kind], set: @escaping (Kind) -> Void
  ) -> some View where Kind.RawValue == String {
    Menu {
      Picker(
        localized("Type"),
        selection: Binding(get: { current }, set: { if current != $0 { set($0) } })
      ) {
        ForEach(choices, id: \.self) { Text(localized($0.rawValue)).tag($0) }
      }.pickerStyle(.inline)
    } label: {
      Image(systemName: "arrow.up.right")
    }.fixedSize().help(localized(current.rawValue))
  }

  func change(_ body: (inout Style) -> Void) {
    var next = value
    body(&next.local)
    editor.edit { try $0.applying(next, to: id, in: diagram.id) }
  }
}
