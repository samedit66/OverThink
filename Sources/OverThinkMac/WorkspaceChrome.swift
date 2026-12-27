import OverThinkCore
import SwiftUI

@Observable @MainActor final class Brand {
  static let current = Brand()
  var theme = Theme.system
  static func themed(
    _ key: KeyPath<OverThinkCore.Preview.Palette.Colors, String>, _ fallback: Color
  ) -> Color {
    guard let colors = current.theme.palette(.light).colors else { return fallback }
    return Color(nsColor: NSColor(rgb: colors[keyPath: key]))
  }
  @MainActor static let mark =
    appResources.url(forResource: "Mark", withExtension: "png")
    .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage!
  static func adaptive(_ light: Int, _ dark: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
          blue: CGFloat(rgb & 255) / 255, alpha: 1)
      })
  }
  static var canvas: Color { themed(\.background, adaptive(0xfafafc, 0x18181b)) }
  static var paper: Color { themed(\.paper, adaptive(0xffffff, 0x252529)) }
  static var side: Color { themed(\.surface, adaptive(0xf5f5f8, 0x202024)) }
  static var ink: Color { themed(\.foreground, adaptive(0x24242f, 0xf4f3fa)) }
  static var sub: Color { themed(\.secondary, adaptive(0x656576, 0xb2b1be)) }
  static var line: Color { themed(\.border, adaptive(0xdfdfe7, 0x3a393f)) }
  static var violet: Color { themed(\.accent, adaptive(0x6843cc, 0xbca2ff)) }
  static var wash: Color {
    current.theme.effect == nil ? adaptive(0xeae4ff, 0x41355d) : violet.opacity(0.16)
  }
}

extension View {
  func navigationHighlight(_ selected: Bool) -> some View {
    self.foregroundStyle(selected ? Brand.violet : Color.primary)
      .fontWeight(selected ? .semibold : .regular)
      .background(Brand.violet.opacity(selected ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7))
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct PendingCount: View {
  let count: Int

  var body: some View {
    if count > 0 {
      Text(String(count)).font(.caption.weight(.semibold)).monospacedDigit()
        .foregroundStyle(Brand.violet).padding(.horizontal, 6).padding(.vertical, 2)
        .background(Brand.violet.opacity(0.14), in: Capsule())
    }
  }
}

struct ZoomControls: View {
  let editor: Editor

  var body: some View {
    HStack(spacing: 18) {
      Button("Уменьшить", systemImage: "minus") { editor.zoom = max(0.1, editor.zoom / 1.2) }
        .labelStyle(.iconOnly)
      Button("\(Int((editor.zoom * 100).rounded()))%") { editor.fit() }.monospacedDigit().help(
        localized("Zoom to Fit"))
      Button("Увеличить", systemImage: "plus") { editor.zoom = min(5, editor.zoom * 1.2) }
        .labelStyle(.iconOnly)
      Button(localized("Zoom to Fit"), systemImage: "viewfinder") { editor.fit() }.labelStyle(
        .iconOnly)
    }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Brand.sub).controlSize(.small)
      .fixedSize()
  }
}

extension Editor {
  var pendingCount: Int { proposals.count + discussion.questions.count }

  func restoreSession(_ item: LibrarySession) {
    updateSession(item) { value in
      value.archived = nil
      if value.removed { try value.bind(nil) }
    }
  }
}

struct ReviewButton: View {
  let editor: Editor

  var body: some View {
    let title = editor.library == nil ? localized("Agent proposals") : "Обсуждения"
    Button {
      editor.showProposals.toggle()
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "tray")
        Text("Обсуждения")
        PendingCount(count: editor.pendingCount)
      }
    }.disabled(editor.file == nil).help(title)
  }
}

struct WorkspaceStatusBar: View {
  let editor: Editor

  var body: some View {
    HStack(spacing: 10) {
      if let item = editor.library, let reason = item.archived {
        Label("Сессия в архиве", systemImage: "lock").help(reason)
        Button("Восстановить") { editor.restoreSession(item) }
      } else if editor.readOnly {
        Label(localized(editor.locked ? "Locked" : "Unknown fields"), systemImage: "lock")
      } else if editor.dirty {
        Text(localized("Unsaved changes"))
      } else if editor.file != nil {
        Label(
          editor.library == nil ? "Сохранено" : "Сохранено · локально", systemImage: "checkmark")
      }
      if editor.abandonedOwner != nil { Button(localized("Unlock…")) { editor.reclaim() } }
      DiagramActions(editor: editor).fixedSize()
      PackageControl(editor: editor)
      Spacer(minLength: 0)
      if let warning = editor.preview?.warnings.first {
        Text(diagnostic(warning)).help(diagnostic(warning)).foregroundStyle(.orange)
      } else if let path = editor.library?.worktree {
        Label(
          URL(fileURLWithPath: path).lastPathComponent,
          systemImage: "point.3.connected.trianglepath.dotted"
        ).help(path)
      }
      Spacer(minLength: 0)
      ZoomControls(editor: editor)
    }.font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(Brand.sub).lineLimit(1)
      .controlSize(.small)
      .padding(.horizontal, 16).frame(height: 32).background(Brand.paper)
  }
}

struct WorkspaceHeader: View {
  let editor: Editor
  @Bindable var active: Editor
  @Binding var columns: NavigationSplitViewVisibility
  @Binding var expanded: Bool
  @Binding var hideInspector: Bool
  let sidebarWidth: CGFloat
  private var inspecting: Bool {
    !editor.reviewing && Inspector(editor: editor, expanded: $expanded).hasContent
  }
  var body: some View {
    HStack(spacing: 6) {
      HStack(spacing: 8) {
        Image(systemName: "square.3.layers.3d").font(.system(size: 17, weight: .medium))
          .foregroundStyle(.white)
          .frame(width: 27, height: 27).background(
            LinearGradient(
              colors: [
                Color(red: 0.57, green: 0.43, blue: 1), Color(red: 0.37, green: 0.19, blue: 0.84),
              ], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 8))
        Text("OverThink").font(.system(size: 15, weight: .semibold)).tracking(-0.4)
      }.padding(.leading, 72).frame(width: sidebarWidth - 34, alignment: .leading)
      Button("Сессии", systemImage: "sidebar.left") {
        if inspecting && expanded && !hideInspector && columns != .detailOnly {
          expanded = false
          columns = .all
        } else {
          columns = columns == .detailOnly ? .all : .detailOnly
        }
      }.labelStyle(.iconOnly).frame(width: 29, height: 29).help("Сессии").keyboardShortcut(
        "s", modifiers: [.command, .control])
      if editor.project != nil {
        Text(
          editor.library?.name ?? editor.file?.url.lastPathComponent ?? editor.project?.name ?? ""
        ).foregroundStyle(Brand.sub)
        Text("/").foregroundStyle(Brand.sub)
        Text(active.diagram?.name ?? "").fontWeight(.semibold).layoutPriority(1)
      }
      Spacer(minLength: 4)
      if editor.project != nil {
        if let diagram = active.diagram, !active.readOnly {
          if let seq = diagram.sequence {
            Toggle(
              localized("Auto reply"),
              isOn: Binding(
                get: { seq.autoReply == true },
                set: { value in
                  active.edit { try $0.settingAutoReply(value, in: diagram.id) }
                })
            ).toggleStyle(.switch).controlSize(.small).fixedSize()
              .help(localized("Add a reply to new synchronous messages"))
          }
          if active.library != nil {
            Button("Комментарий", systemImage: "text.bubble") {
              if let target = active.selection ?? active.selectedNote ?? active.selectedConnection
                ?? active.current
              {
                active.openComment(target)
              }
            }.labelStyle(.iconOnly).help("Комментарий")
          }
          Button("Отменить правку", systemImage: "arrow.uturn.backward") {
            active.undoManager?.undo()
          }.labelStyle(.iconOnly).help("Отменить правку")
          Button("Повторить правку", systemImage: "arrow.uturn.forward") {
            active.undoManager?.redo()
          }.labelStyle(.iconOnly).help("Повторить правку")
          Rectangle().fill(Brand.line).frame(width: 1, height: 18).padding(.horizontal, 6)
        }
        ReviewButton(editor: editor).fixedSize()
        Rectangle().fill(Brand.line).frame(width: 1, height: 18).padding(.horizontal, 6)
        let shown = inspecting && columns != .detailOnly && !hideInspector
        Button {
          if editor.reviewing {
            active.showExportOptions = true
          } else if inspecting {
            columns = .all
            hideInspector = shown
          } else if !editor.readOnly {
            editor.properties = .diagram
          }
        } label: {
          Image(systemName: editor.reviewing ? "square.and.arrow.up" : "rectangle.split.1x2").font(
            .system(size: 15)
          )
          .foregroundStyle(shown ? Brand.violet : Brand.ink).frame(width: 29, height: 29)
          .background(shown ? Brand.wash : Color.clear, in: RoundedRectangle(cornerRadius: 7))
          .contentShape(Rectangle())
        }.help(editor.reviewing ? localized("Export") : "Свойства")
          .accessibilityLabel(editor.reviewing ? localized("Export") : "Свойства")
          .accessibilityAddTraits(shown ? .isSelected : [])
          .contextMenu {
            Button(localized("Export")) { active.showExportOptions = true }.disabled(
              active.preview == nil)
            if !editor.reviewing {
              Button(localized("Styles")) {
                columns = .all
                expanded = false
                editor.stylesTab = true
              }
            }
          }
          .popover(isPresented: $active.showExportOptions) {
            ExportPopover(editor: active).frame(minWidth: 250)
          }
      }
    }.buttonStyle(.plain).foregroundStyle(Brand.ink).font(.system(size: 13)).lineLimit(1)
      .padding(.horizontal, 12).frame(height: 50).background(Brand.paper).gesture(
        WindowDragGesture(), including: .gesture)
  }
}
