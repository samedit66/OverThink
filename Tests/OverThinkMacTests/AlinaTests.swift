import AppKit
import Testing

@testable import OverThinkMac

@MainActor
@Test(arguments: AlinaPose.spriteNames)
func alinaSpriteIsVisibleAndTransparent(_ pose: String) throws {
  let url = try #require(appResources.url(forResource: "Alina" + pose, withExtension: "png"))
  let image = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
  #expect(image.pixelsWide == image.pixelsHigh)
  #expect(image.colorAt(x: 0, y: 0)?.alphaComponent == 0)
  let center = image.pixelsWide / 2
  #expect(image.colorAt(x: center, y: center)?.alphaComponent == 1)
}

@Test func alinaPutsAwayBookBeforeEmbroidery() {
  let sequence = AlinaPose.embroidery.transition(from: .git)
  #expect(
    sequence.map(\.name) == ["GitLower", "GitClosed", "GitSide", "Look", "HoopSide", "HoopLap"])
  #expect(
    AlinaPose.git.transition(from: .embroidery).map(\.name) == sequence.reversed().map(\.name))
}

@Test func alinaBenchSupportsStayFixed() throws {
  func bottom(_ name: String) throws -> Data {
    let url = try #require(appResources.url(forResource: "Alina" + name, withExtension: "png"))
    let image = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
    let pixels = try #require(image.bitmapData)
    let rows = image.pixelsHigh / 5
    return Data(
      bytes: pixels.advanced(by: (image.pixelsHigh - rows) * image.bytesPerRow),
      count: rows * image.bytesPerRow)
  }
  let reference = try bottom("Look")
  for name in AlinaPose.spriteNames {
    let matches = try bottom(name) == reference
    #expect(matches, "Unexpected bench movement in \(name)")
  }
}

@Test func alinaFollowsPointerWithoutSnapping() {
  let placement = CompanionPlacement(canvas: CGSize(width: 960, height: 560))
  let start = CGPoint(x: 1, y: 1)
  let drop = placement.moved(from: start, by: CGSize(width: -600, height: -150))
  #expect(placement.center(at: drop) == CGPoint(x: 280, y: 330))
  let next = placement.moved(from: drop, by: CGSize(width: 8, height: -10))
  #expect(placement.center(at: next) == CGPoint(x: 288, y: 320))
  let smaller = CompanionPlacement(canvas: CGSize(width: 560, height: 320))
  #expect(smaller.center(at: drop) == CGPoint(x: 180, y: 180))
}

@Test func alinaStaysVisibleAtEdgesAndPreservesCollapsedAxis() {
  let placement = CompanionPlacement(canvas: CGSize(width: 400, height: 300))
  let corner = placement.moved(from: .zero, by: CGSize(width: 500, height: -100))
  #expect(placement.center(at: corner) == CGPoint(x: 320, y: 80))
  let narrow = CompanionPlacement(canvas: CGSize(width: 120, height: 300))
  let moved = narrow.moved(from: corner, by: CGSize(width: -100, height: 250))
  #expect(moved == CGPoint(x: 1, y: 1))
  #expect(narrow.center(at: moved) == CGPoint(x: 60, y: 240))
}
