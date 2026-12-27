import SwiftUI

/// The origin follows document coordinates. Skip intermediate dots when zoomed out.
struct CanvasGrid: View {
  let editor: Editor
  @AppStorage("showCanvasGrid") private var enabled = true

  static func spacing(zoom: CGFloat) -> CGFloat {
    var step = 18 * max(0.1, zoom)
    while step < 12 { step *= 2 }
    return step
  }

  var body: some View {
    if enabled {
      let spacing = Self.spacing(zoom: editor.zoom)
      let origin = editor.offset
      let dot = Brand.themed(\.grid, Brand.adaptive(0xdad7e9, 0x3c3948))
      Canvas { context, size in
        let x = origin.width.truncatingRemainder(dividingBy: spacing)
        let y = origin.height.truncatingRemainder(dividingBy: spacing)
        var dots = Path()
        for row in stride(from: y, through: size.height, by: spacing) {
          for column in stride(from: x, through: size.width, by: spacing) {
            dots.addEllipse(in: CGRect(x: column - 0.9, y: row - 0.9, width: 1.8, height: 1.8))
          }
        }
        context.fill(dots, with: .color(dot))
      }.allowsHitTesting(false).accessibilityHidden(true)
    }
  }
}
