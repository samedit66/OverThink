import AppKit
import Testing

@testable import OverThinkMac

@Test func litovkinGetsUpAndReturnsToChair() {
  let drawing = LitovkinPose.drawing
  #expect(
    drawing.transition(from: .reading).map(\.name) == ["Close", "Lean", "Rise", "Turn", "Roll"])
  #expect(drawing.frames.last?.name == "Check")
  #expect(drawing.hovered == drawing)
  #expect(!drawing.repeats)
  #expect(
    LitovkinPose.reading.transition(from: drawing).map(\.name) == [
      "Roll", "Turn", "Rise", "Lean", "Close",
    ])
}

@MainActor @Test func litovkinFramesAreBundled() throws {
  var names = Set<String>()
  for pose in LitovkinPose.allCases {
    names.insert(pose.rawValue)
    for previous in LitovkinPose.allCases {
      for frame in pose.transition(from: previous) + pose.frames {
        #expect(frame.milliseconds > 0)
        names.insert(frame.name)
      }
    }
  }
  #expect(names == LitovkinPose.spriteNames)
  for name in names {
    let url = try #require(appResources.url(forResource: "Litovkin" + name, withExtension: "png"))
    let image = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
    #expect(image.pixelsWide == image.pixelsHigh)
    #expect(image.colorAt(x: 0, y: 0)?.alphaComponent == 0)
  }
}
