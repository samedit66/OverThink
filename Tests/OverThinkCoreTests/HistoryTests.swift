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
