import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import OverThinkCore

private func example() throws -> String {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  return try String(contentsOf: root.appending(path: "Examples/Domain.ot"), encoding: .utf8)
}

@Test func sharedModelAndSelection() throws {
  let project = try Project(data: Data(example().utf8))
  #expect(project.classes.count == 3)
  let domain = try project.select("Domain")
  let storage = try project.select("Storage")
  #expect(storage.nodes.first?.elementId == domain.nodes[1].elementId)
  #expect(try project.select(storage.id.uuidString).name == "Storage")
  #expect(throws: ProjectError.self) { try project.select(nil) }
  #expect(throws: ProjectError.self) { try project.select("Missing") }
}

@Test func unsupportedVersionBeforeModelDecoding() {
  #expect(throws: ProjectError.self) { try Project(data: Data(#"{"version":5}"#.utf8)) }
}

@Test func rejectInvalidGraphsAndFrames() throws {
  let source = try example()
  for (old, new) in [
    ("LocalStore", "LoginService"),
    ("D835112D-C82D-49A4-934F-6CAF401AB01E", "44431355-1FA5-470C-B1D3-50D5AD32040A"),
    ("\"from\" : \"802780C0", "\"from\" : \"FFFFFFFF"),
    ("\"x\" : 20", "\"width\" : -1"),
    ("\"y\" : 160", "\"width\" : 50"),
    ("\"elementId\" : \"802780C0", "\"elementId\" : \"FFFFFFFF"),
  ] {
    let changed = source.replacingOccurrences(of: old, with: new)
    #expect(throws: ProjectError.self) { try Project(data: Data(changed.utf8)) }
  }
}

@Test func preserveManualPositionsAndDetectOverlap() throws {
  let source = try example().replacingOccurrences(of: "\"y\" : 160", with: "\"y\" : 10")
  let project = try Project(data: Data(source.utf8))
  let preview = try Preview(project: project, diagram: project.select("Storage"))
  #expect(preview.warnings.count == 1)
  #expect(preview.boxes.allSatisfy { $0.rect.origin == CGPoint(x: 20, y: 10) })
}

@Test func repeatablePreviewAndValidImages() throws {
  let project = try Project(data: Data(example().utf8))
  let domain = try project.select("Domain")
  let preview = try Preview(project: project, diagram: domain)
  #expect(preview.warnings.isEmpty)
  let second = try Preview(project: project, diagram: domain)
  #expect(preview.boxes.map(\.rect) == second.boxes.map(\.rect))
  let png = try preview.render(format: "png")
  let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
  let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
  #expect(image.width == Int(preview.bounds.width) * 2)
  let pdf = try preview.render(format: "pdf")
  let provider = try #require(CGDataProvider(data: pdf as CFData))
  #expect(CGPDFDocument(provider)?.numberOfPages == 1)
}
