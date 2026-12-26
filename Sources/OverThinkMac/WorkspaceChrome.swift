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
