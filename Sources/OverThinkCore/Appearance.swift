import Foundation

extension Style {
  package func over(_ base: Style) -> Style {
    var result = Style(
      fill: fill ?? base.fill, stroke: stroke ?? base.stroke, text: text ?? base.text,
      lineWidth: lineWidth ?? base.lineWidth)
    result.arrow = arrow?.over(base.arrow ?? ArrowStyle()) ?? base.arrow
    return result
  }
}

package struct Appearance: Equatable {
  package var name: String?
  package var local: Style
  package init(name: String? = nil, local: Style = Style()) {
    self.name = name
    self.local = local
  }
}

protocol Styled {
  var style: String? { get set }
  var overrides: Style? { get set }
}
extension Node: Styled {}
extension Route: Styled {}
extension Note: Styled {}
extension Container: Styled {}
extension SequenceDiagram.Participant: Styled {}
extension SequenceDiagram.Event: Styled {}

extension Styled {
  var appearance: Appearance {
    get { Appearance(name: style, local: overrides ?? Style()) }
    set {
      style = newValue.name
      overrides = newValue.local == Style() ? nil : newValue.local
    }
  }
  func resolved(_ project: Project) -> Style? {
    let base = style.flatMap { project.document.styles?[$0] }
    return overrides?.over(base ?? Style()) ?? base
  }
}

extension Diagram {
  package func appearance(_ id: UUID) -> Appearance? {
    if let node = nodes.first(where: { $0.elementId == id }) { return node.appearance }
    if relations.contains(id) {
      return routes?.first(where: { $0.relationId == id })?.appearance ?? Appearance()
    }
    if let box = containers?.first(where: { $0.id == id }) { return box.appearance }
    if let note = notes?.first(where: { $0.id == id }) { return note.appearance }
    if let p = sequence?.participants.first(where: { $0.id == id }) { return p.appearance }
    return sequence?.orderedEvents.first(where: { $0.id == id })?.appearance
  }

  mutating func visitStyles(_ body: (UUID, inout Appearance) -> Void) {
    func visit<T: Styled>(_ id: UUID, _ value: inout T) {
      var draft = value.appearance
      body(id, &draft)
      if value.appearance != draft { value.appearance = draft }
    }
    func events(_ list: inout [SequenceDiagram.Event]) {
      for i in list.indices {
        visit(list[i].id, &list[i])
        if var branches = list[i].branches {
          for j in branches.indices { events(&branches[j].events) }
          list[i].branches = branches
        }
      }
    }
    for i in nodes.indices { visit(nodes[i].elementId, &nodes[i]) }
    if var items = routes {
      for i in items.indices { visit(items[i].relationId, &items[i]) }
      routes = items
    }
    if var items = containers {
      for i in items.indices { visit(items[i].id, &items[i]) }
      containers = items
    }
    if var items = notes {
      for i in items.indices { visit(items[i].id, &items[i]) }
      notes = items
    }
    if var seq = sequence {
      for i in seq.participants.indices { visit(seq.participants[i].id, &seq.participants[i]) }
      events(&seq.events)
      sequence = seq
    }
  }

  package func uses(_ name: String) -> Int {
    var copy = self
    var count = 0
    copy.visitStyles { _, value in if value.name == name { count += 1 } }
    return count
  }
}

extension Project {
  package func applying(_ appearance: Appearance, to id: UUID, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, _ in
      guard view.appearance(id) != nil else { throw ProjectError("Unknown selection") }
      if view.relations.contains(id), view.routes?.contains(where: { $0.relationId == id }) != true
      {
        view.routes = (view.routes ?? []) + [.empty(id)]
      }
      view.visitStyles { key, value in if key == id { value = appearance } }
    }
  }

  package func savingStyle(_ style: Style, named name: String, replacing old: String? = nil) throws
    -> Project
  {
    var copy = document
    var styles = copy.styles ?? [:]
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ProjectError("Empty name")
    }
    guard old == name || styles[name] == nil else { throw ProjectError("Style already exists") }
    if let old, old != name {
      guard styles.removeValue(forKey: old) != nil else { throw ProjectError("Unknown style") }
      for i in copy.diagrams.indices {
        copy.diagrams[i].visitStyles { _, value in if value.name == old { value.name = name } }
      }
    }
    styles[name] = style
    copy.styles = styles
    return try Project(document: copy, unknownField: unknownField)
  }

  package func removingStyle(_ name: String) throws -> Project {
    var copy = document
    guard let base = copy.styles?.removeValue(forKey: name) else {
      throw ProjectError("Unknown style")
    }
    for i in copy.diagrams.indices {
      copy.diagrams[i].visitStyles { _, value in
        if value.name == name { value = Appearance(local: value.local.over(base)) }
      }
    }
    return try Project(document: copy, unknownField: unknownField)
  }
}

extension Project {
  package func appearanceBase(for id: UUID, in diagram: Diagram) -> Style {
    let palette = Preview.Palette.document
    var style = Style(
      fill: palette.fill, stroke: palette.accent, text: palette.foreground, lineWidth: 1.5)
    let event = diagram.sequence?.orderedEvents.first { $0.id == id }
    if diagram.notes?.contains(where: { $0.id == id }) == true || event?.kind == .note {
      style.fill = palette.noteFill
      style.stroke = palette.noteStroke
    } else if diagram.containers?.contains(where: { $0.id == id }) == true {
      style.fill = "#FAF8FF"
      style.text = palette.accent
    } else if diagram.relations.contains(id) || event != nil {
      style.fill = nil
      style.stroke = palette.foreground
      if diagram.type == .useCase { style.text = palette.accent }
    } else if let item = classes[id], item.kind == .class, item.stereotypes?.isEmpty != false {
      style.fill = "#FFFFFF"
    }
    return diagram.appearance(id)?.name.flatMap { document.styles?[$0] }?.over(style) ?? style
  }
}
