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
