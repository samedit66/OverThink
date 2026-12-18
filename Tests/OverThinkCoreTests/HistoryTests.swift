import Foundation
import Testing

@testable import OverThinkCore

@Test func adjacentHistoryAndSelectiveUndo() throws {
  let fm = FileManager.default
  let dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: dir) }
  let url = dir.appending(path: "A.ot")
  let p = try Project.empty(named: "Before").addingDiagram("One", kind: .class)
  try p.encoded().write(to: url)
  let f = try ProjectFile(url)
  let d = p.diagrams[0].id
  try f.update { try $0.renamed(d, to: "Two") }
  try f.save(historyEnabled: false)
  #expect(!fm.fileExists(atPath: dir.appending(path: ".history").path))
  try f.update { try $0.renamed(d, to: "Three") }
  try f.save(source: "agent")
  let first = try f.history.entries
  #expect(first.count == 2)
  try f.update { try $0.renamed(p.document.id, to: "After") }
  try f.save()
  let merged = try f.history.reverting(first[1].id.uuidString, in: f.project)
  #expect(merged.name == "After")
  #expect(merged.diagrams.first?.name == "Two")
  let conflict = try f.project.renamed(d, to: "Four")
  #expect(throws: ProjectFile.Failure.conflict) {
    try f.history.reverting(first[1].id.uuidString, in: conflict)
  }
  let copy = dir.appending(path: "B.ot")
  try fm.copyItem(at: url, to: copy)
  #expect(try ProjectFile(copy).history.entries.isEmpty)
  let proposal = try f.withWriter {
    try f.history.propose(f.project, merged, summary: "review", warnings: [])
  }
  #expect(try f.history.load(proposal.candidate).revisionHash == merged.revisionHash)
  #expect(try ProjectFile(url).project.diagrams.first?.name == "Three")
  try f.withWriter { try f.history.dismiss(proposal.id) }
  #expect(try f.history.proposals.isEmpty)
}

@Test func renameCheckpointAndPrune() throws {
  let fm = FileManager.default
  let dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: dir) }
  let url = dir.appending(path: "Before.ot")
  let p = try Project.empty()
  try p.encoded().write(to: url)
  let f = try ProjectFile(url)
  try f.withWriter { try f.history.record(p, p, source: "gui", summary: "Keep", checkpoint: true) }
  let moved = dir.appending(path: "After.ot")
  try fm.moveItem(at: url, to: moved)
  let g = try ProjectFile(moved)
  #expect(try g.history.entries.last?.summary == "Keep")
  try g.update { try $0.addingDiagram("A", kind: .class) }
  try g.save()
  try g.withWriter { try g.history.prune(keeping: 1) }
  let records = try g.history.entries
  #expect(records.count == 2)
  #expect(records.first?.checkpoint == true)
  #expect(try g.history.load(records[0].snapshot).diagrams.isEmpty)
  try fm.copyItem(at: moved, to: url)
  #expect(try ProjectFile(url).history.entries.isEmpty)
}

@Test func historyFailureDoesNotReplaceDocument() throws {
  let fm = FileManager.default
  let dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: dir) }
  let url = dir.appending(path: "Before.ot")
  let bytes = try Project.empty().encoded()
  try bytes.write(to: url)
  try Data().write(to: dir.appending(path: ".history"))
  let file = try ProjectFile(url)
  try file.update { try $0.addingDiagram("D", kind: .class) }
  #expect(throws: (any Error).self) { try file.save() }
  #expect(try Data(contentsOf: url) == bytes)
  #expect(file.isLocked)
  try file.save(historyEnabled: false)
  #expect(!file.isLocked)
}
