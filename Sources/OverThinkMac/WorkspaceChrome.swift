import OverThinkCore
import SwiftUI

enum Brand {
  @MainActor static let mark =
    appResources.url(forResource: "Mark", withExtension: "png")
    .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage!
  static let canvas = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.094, green: 0.094, blue: 0.106, alpha: 1)
        : NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1)
    })
  static let violet = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.75, green: 0.55, blue: 1, alpha: 1)
        : NSColor(srgbRed: 0.43, green: 0.14, blue: 0.8, alpha: 1)
    })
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
    HStack(spacing: 5) {
      Button("Уменьшить", systemImage: "minus") { editor.zoom = max(0.1, editor.zoom / 1.2) }
        .labelStyle(.iconOnly)
      Button("\(Int((editor.zoom * 100).rounded()))%") { editor.fit() }.monospacedDigit().help(
        localized("Zoom to Fit"))
      Button("Увеличить", systemImage: "plus") { editor.zoom = min(5, editor.zoom * 1.2) }
        .labelStyle(.iconOnly)
      Button(localized("Zoom to Fit"), systemImage: "viewfinder") { editor.fit() }.labelStyle(
        .iconOnly)
    }.controlSize(.small).fixedSize()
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
        Image(systemName: editor.pendingCount > 0 ? "tray.full.fill" : "tray")
        Text(title)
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
        Label("Сохранено", systemImage: "checkmark")
      }
      if editor.abandonedOwner != nil { Button(localized("Unlock…")) { editor.reclaim() } }
      DiagramActions(editor: editor).fixedSize()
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
    }.font(.callout).foregroundStyle(.secondary).lineLimit(1).controlSize(.small)
      .padding(.horizontal, 12).padding(.vertical, 6).background(.bar)
  }
}
