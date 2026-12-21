import SwiftUI

struct ToolHint: View {
  let title: String

  var body: some View {
    Text(title)
      .font(.callout).fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 8).padding(.vertical, 5)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
      .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}

// Resolve the button's bounds outside the scrolling palette so the hint isn't clipped.
struct HoveredTool: PreferenceKey {
  let title: String
  let bounds: Anchor<CGRect>

  static func reduce(value: inout HoveredTool?, nextValue: () -> HoveredTool?) {
    value = value ?? nextValue()
  }
}

extension ToolPosition {
  func hintOffset(for button: CGRect, hint: CGSize, in area: CGSize) -> CGPoint {
    let gap: CGFloat = 8
    var x = button.midX - hint.width / 2
    var y = button.midY - hint.height / 2
    switch self {
    case .top: y = button.maxY + gap
    case .bottom: y = button.minY - hint.height - gap
    case .left: x = button.maxX + gap
    case .right: x = button.minX - hint.width - gap
    }
    return CGPoint(
      x: max(4, min(x, area.width - hint.width - 4)),
      y: max(4, min(y, area.height - hint.height - 4)))
  }
}
