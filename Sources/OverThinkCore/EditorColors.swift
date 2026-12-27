import Foundation

extension Preview.Palette {
  package struct Colors: Sendable {
    package let background, paper, surface, foreground, secondary, border, grid, wire: String
    let badges: [ClassHeader: String]
    package var accent: String { badge(.violet) }
    package func badge(_ kind: ClassHeader) -> String { badges[kind] ?? kind.rawValue }
    static let ice = Colors(
      background: "#EEF7FB", paper: "#F8FCFF", surface: "#FCFEFF", foreground: "#172F43",
      secondary: "#506E82", border: "#C8DCE6", grid: "#BDD7E6", wire: "#668DA6",
      badges: [
        .violet: "#097DAB", .blue: "#476CCE", .green: "#09898D", .orange: "#6275A0",
        .pink: "#A75C89",
      ])
    static let stars = Colors(
      background: "#10132A", paper: "#181C37", surface: "#1C203C", foreground: "#F1F0FF",
      secondary: "#B8BDDB", border: "#373D61", grid: "#313859", wire: "#939BC2",
      badges: [
        .violet: "#F4CE82", .blue: "#B0A5FF", .green: "#88C7DF", .orange: "#E69FBD",
        .pink: "#98AAF7",
      ])
    static let blood = Colors(
      background: "#130F12", paper: "#1C171A", surface: "#221C20", foreground: "#F8EFF0",
      secondary: "#C1AEB3", border: "#423338", grid: "#34262B", wire: "#987D84",
      badges: [
        .violet: "#FF5267", .blue: "#D88E95", .green: "#F49D85", .orange: "#C8A6B0",
        .pink: "#E86C88",
      ])
  }

  package var colors: Colors? {
    switch self {
    case .icedOut: .ice
    case .starStruck: .stars
    case .blood: .blood
    default: nil
    }
  }
  package var isDark: Bool { self == .dark || self == .starStruck || self == .blood }
  var secondary: String { colors?.secondary ?? (isDark ? "#B2B1BE" : "#656576") }
  func headerTint(_ kind: ClassHeader) -> String {
    guard let colors, let a = Int(colors.badge(kind).dropFirst(), radix: 16),
      let b = Int(surface.dropFirst(), radix: 16)
    else { return kind.tint(dark: isDark) }
    return "#"
      + [16, 8, 0].map { shift in
        let x = (a >> shift) & 255
        let y = (b >> shift) & 255
        return String(format: "%02X", (x * 13 + y * 87 + 50) / 100)
      }.joined()
  }
}
