import OverThinkCore
import SwiftUI

final class MenuAction: NSMenuItem {
  let run: () -> Void
  init(_ title: String, run: @escaping () -> Void) {
    self.run = run
    super.init(title: localized(title), action: #selector(invoke), keyEquivalent: "")
    target = self
  }
  required init(coder: NSCoder) { fatalError("Programmatic menu item") }
  @objc private func invoke() { run() }
}

extension Board {
  func compartment(_ id: UUID, at point: CGPoint) -> Compartment? {
    state?.preview?.compartments[id]?.first { $0.frame.contains(point) }
  }

  func note(at point: CGPoint) -> UUID? {
    guard let state else { return nil }
    return state.editor.diagram?.notes?.last {
      state.preview?.noteFrames[$0.id]?.contains(point) == true
    }?.id
  }

  func participant(at point: CGPoint) -> UUID? {
    guard let preview = state?.preview else { return nil }
    return preview.frames.first { _, frame in
      frame.contains(point)
        || (point.y > frame.maxY && point.y <= preview.bounds.maxY
          && abs(point.x - frame.midX) < 10 / (state?.zoom ?? 1))
    }?.key
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    guard let state else { return nil }
    let editor = state.editor
    let p = point(event)
    let menu = NSMenu()
    func add(_ title: String, _ action: @escaping () -> Void) {
      menu.addItem(MenuAction(title, run: action))
    }
    func comment(_ target: UUID, in actions: NSMenu) {
      if editor.library != nil {
        actions.addItem(MenuAction("Оставить комментарий…") { editor.openComment(target) })
      }
    }
    editor.connectionTool = nil
    if !editor.readOnly {
      if let id = note(at: p) {
        comment(id, in: menu)
        add("Edit Note…") { editor.startNote(id) }
      } else if editor.diagram?.type == .sequence,
        let message = state.preview?.relations(at: p, tolerance: 5 / state.zoom).first
          ?? state.preview?.messageFrames.first(where: { $0.value.contains(p) })?.key
      {

        comment(message, in: menu)
        if editor.diagram?.noteText(message) != nil {
          add("Edit Note…") { editor.startNote(message) }
        }
        add("Properties…") { editor.properties = .event(message) }
        add("Move To…") {
          editor.event = message
          editor.action = "Move Event"
        }
      } else if let hit = state.preview?.frames.first(where: { $0.value.contains(p) }) {
        let id = hit.key
        editor.selection = id
        if let section = compartment(id, at: p) {
          let title =
            section.kind == .operation
            ? "Add Method…" : section.kind == .literal ? "Add Literal…" : "Add Field…"
          add(title) {
            if !editor.startSection(id, kind: section.kind) {
              editor.properties = .newMember(id, section.kind)
            }
          }
          if let row = section.member(at: p) {
            if section.kind != .literal {
              add("Edit Signature…") { editor.startSection(id, kind: section.kind, at: p) }
            }
            add("Properties…") { editor.properties = .member(row) }
          }
        } else {
          add("Rename…") {
            editor.inlineName = editor.selectedName
            editor.renaming = id
          }
          add("Properties…") { editor.properties = .element(id) }
        }
        if editor.diagram?.type == .class {
          add("Add Members…") { editor.action = "Members" }
        }
        add("Connect…") { editor.action = "Connect" }
        add("Duplicate") { editor.duplicate() }
        add("Copy UUID") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(id.uuidString, forType: .string)
        }
        if let diagram = editor.diagram, let value = diagram.appearance(id) {
          add("Save as style…") {
            if let base = editor.project?.appearanceBase(for: id, in: diagram) {
              editor.createStyle(value.local.over(base), assign: id)
            }
          }
        }
        comment(id, in: menu)
        add("Attach Note…") {
          editor.noteAnchor = id
          editor.action = "Note"
        }
        menu.addItem(.separator())
        add("Remove from Diagram") { editor.removeFromDiagram(id) }
      } else if let diagram = editor.diagram, let preview = state.preview,
        case let ids = preview.relations(at: p, tolerance: 5 / state.zoom), !ids.isEmpty
      {
        for id in ids {
          let actions: NSMenu
          if ids.count > 1,
            let edge = editor.project?.document.model.relations.first(where: { $0.id == id })
          {
            let from = editor.elements.first { $0.id == edge.from }?.name ?? ""
            let to = editor.elements.first { $0.id == edge.to }?.name ?? ""
            let item = NSMenuItem(
              title: from + " → " + to + " · " + localized(edge.kind.rawValue), action: nil,
              keyEquivalent: "")
            actions = NSMenu()
            item.submenu = actions
            menu.addItem(item)
          } else {
            actions = menu
          }
          if diagram.type != .sequence {
            let routing = NSMenuItem(title: localized("Routing"), action: nil, keyEquivalent: "")
            let choices = NSMenu()
            let current = editor.routing(id, in: diagram)
            for mode in Routing.allCases {
              let item = MenuAction(mode.rawValue) {
                if mode != current { editor.setRouting(mode, for: id, in: diagram) }
              }
              item.state = mode == current ? .on : .off
              choices.addItem(item)
            }
            routing.submenu = choices
            actions.addItem(routing)
            actions.addItem(MenuAction("Reverse") { editor.reverse(id) })
            actions.addItem(.separator())
            if let i = preview.nearestSegment(id, at: p),
              preview.labelFrame(id)?.contains(p) != true
            {
              actions.addItem(
                MenuAction("Add bend here") {
                  editor.selection = nil
                  editor.selectedConnection = id
                  editor.edit {
                    try $0.editArrow(
                      id, in: diagram, preview: preview, handle: .insertBend(i), start: p, point: p)
                  }
                })
            }
            actions.addItem(MenuAction("Reset route") { editor.resetRoute(id) })
          }
          comment(id, in: actions)
          actions.addItem(
            MenuAction("Relation Properties…") { editor.properties = .relation(id) })
          actions.addItem(
            MenuAction("Remove from Diagram") {
              editor.edit { try $0.removingRelation(id, in: diagram.id, everywhere: false) }
            })
          actions.addItem(
            MenuAction("Delete from Model…") { editor.deleteRelation(id, in: diagram.id) })
        }
      } else {
        if let id = editor.current { comment(id, in: menu) }
        add("Add Element…") {
          editor.pending = p
          editor.action = "Element"
        }
        add("Add Note…") {
          editor.pending = p
          editor.action = "Note"
        }
        menu.addItem(.separator())
        add("Arrange Diagram") { editor.layout() }
        if editor.diagram?.type == .class {
          add("Group by package") { editor.layout(groupByPackage: true) }
        }
      }
      menu.addItem(.separator())
    }
    add("Zoom to Fit") { editor.fit() }
    return menu
  }
}
