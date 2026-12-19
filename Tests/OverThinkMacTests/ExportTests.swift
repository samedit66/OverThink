import AppKit
import Testing

@testable import OverThinkMac

@MainActor @Test func exportPasteboardTypes() throws {
  let board = NSPasteboard.withUniqueName()
  defer { board.releaseGlobally() }
  let bytes = Data([0, 255, 1])
  for (format, type) in [("png", NSPasteboard.PasteboardType.png), ("pdf", .pdf)] {
    try copyExport(bytes, format: format, to: board)
    #expect(board.data(forType: type) == bytes)
  }
  for format in ["svg", "puml", "mmd"] {
    let source = "Диаграмма \(format)"
    try copyExport(Data(source.utf8), format: format, to: board)
    #expect(board.string(forType: .string) == source)
  }
}
