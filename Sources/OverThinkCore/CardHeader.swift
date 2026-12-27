import Foundation

struct CardHeader {
  let title: String
  let caption: String
  var italic = false

  static let titleSize = 18.0
  static let inset = 14.0
  static let side = 22.0
  static let titleInset = inset + side + 11

  var minimumWidth: CGFloat {
    max(
      Self.titleInset + measure(title, Self.titleSize, true, italic: italic) + Self.inset,
      measure(caption, 13) + 40)
  }
}

extension Scene {
  var cardBorder: String { palette.colors?.border ?? (palette.isDark ? "#484751" : "#DFDFE7") }

  mutating func drawCard(
    _ card: CardHeader, letter: String, color: ClassHeader, rect: CGRect,
    header: CGFloat, style: Style? = nil
  ) {
    let center = rect.minY + header / 2
    let titleCenter = center + (card.caption.isEmpty ? 0 : 9)
    let border = style?.stroke ?? cardBorder
    let dark = palette.isDark
    let tint = style?.fill ?? palette.headerTint(color)
    let badge =
      palette.colors?.badge(color) ?? (dark && color == .violet ? palette.accent : color.rawValue)
    let top = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: header)
    shapes.append(.box(rect, fill: palette.surface, stroke: border, width: 1, radius: 10))
    shapes.append(.box(top, fill: tint, stroke: tint, width: 0, radius: 10))
    if header < rect.height {
      shapes.append(
        .box(
          CGRect(x: top.minX, y: top.maxY - 10, width: top.width, height: 10),
          fill: tint, stroke: tint, width: 0, radius: 0))
    }
    shapes.append(
      .box(rect, fill: nil, stroke: border, width: style?.lineWidth ?? 1.25, radius: 10))
    let side = CardHeader.side
    let icon = CGRect(
      x: rect.minX + CardHeader.inset, y: titleCenter - side / 2, width: side, height: side)
    shapes.append(.box(icon, fill: badge, stroke: badge, width: 0, radius: 5))
    centered(
      letter, icon.midX, icon.midY + 4, 12, true,
      dark && palette.colors != nil ? palette.background : "#FFFFFF")

    if !card.caption.isEmpty {
      centered(card.caption, rect.midX, center - 8, 13, false, style?.text ?? palette.accent)
    }
    shapes.append(
      .text(
        card.title, CGPoint(x: rect.minX + CardHeader.titleInset, y: titleCenter + 6),
        size: CardHeader.titleSize, bold: true, ink: style?.text ?? palette.foreground,
        italic: card.italic))
  }
}
