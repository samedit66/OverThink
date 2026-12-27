import OverThinkCore
import SwiftUI
import Testing

@testable import OverThinkMac

@MainActor @Test func bulbsFollowTransformedRoutes() {
  let path: [CGPoint] = [.zero, .zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 120)]
  let offset = CGSize(width: 23, height: -17)
  let bulbs = ConnectionLights.points(path, zoom: 1.5, offset: offset, intensity: 2)
  #expect(bulbs.count > 4)
  #expect(
    bulbs.allSatisfy {
      ($0.y == -17 && $0.x > 33 && $0.x <= 173) || ($0.x == 173 && $0.y > -17 && $0.y < 153)
    })
  #expect(
    ConnectionLights.points(path, zoom: 1.5, offset: offset, intensity: 3).count > bulbs.count)
  #expect(ConnectionLights.points(path, zoom: 0.1, offset: offset, intensity: 3).isEmpty)
}

@MainActor @Test func themeSettingsAreIndependent() {
  let themes = Theme.allCases.filter { $0.effect != nil }
  #expect(Set(themes.map(\.effectKey)).count == 3)
  #expect(Theme.system.palette(.dark) == .dark)
  #expect(Theme.icedOut.scheme == .light)
  #expect(Theme.blood.scheme == .dark)
  #expect(Theme.starStruck.scheme == .dark)
}
