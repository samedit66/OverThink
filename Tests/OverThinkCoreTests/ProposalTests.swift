import Foundation
import Testing

@testable import OverThinkCore

@Test func proposalMergePreservesIndependentEdits() throws {
  let base = try Project.empty(named: "Before").addingDiagram("One", kind: .class)
  let d = base.diagrams[0].id
  let candidate = try base.renamed(d, to: "Two")
  let current = try base.renamed(base.document.id, to: "After")
  let merged = try current.merging(from: base, to: candidate)
  #expect(merged.name == "After")
  #expect(merged.diagrams.first?.name == "Two")
  let conflict = try current.renamed(d, to: "Three")
  #expect(throws: ProjectFile.Failure.conflict) {
    try conflict.merging(from: base, to: candidate)
  }
}
