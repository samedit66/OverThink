import Foundation
import OverThinkCore
import Testing

@testable import OverThinkMac

@MainActor
private func withProposal(_ test: (Editor, PendingProposal, URL) throws -> Void) throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let url = directory.appending(path: "Review.ot")
  let base = try Project.empty(named: "Demo").addingDiagram("One", kind: .class)
  try base.encoded().write(to: url)
  let editor = Editor()
  editor.reset(base, file: try ProjectFile(url))
  defer { editor.discardProject() }
  let candidate = try base.renamed(base.diagrams[0].id, to: "Two")
  let proposal = PendingProposal(summary: "Rename", base: base, candidate: candidate, warnings: [])
  editor.proposals = [proposal]
  try test(editor, proposal, url)
}

@MainActor @Test func acceptAndUndo() throws {
  try withProposal { editor, proposal, url in
    let undo = UndoManager()
    editor.undoManager = undo
    undo.groupsByEvent = false
    undo.beginUndoGrouping()
    try editor.accept(proposal)
    undo.endUndoGrouping()
    #expect(!editor.hasPendingProposals)
    #expect(!editor.dirty)
    #expect(try ProjectFile(url).project.diagrams.first?.name == "Two")
    undo.undo()
    #expect(editor.project?.diagrams.first?.name == "One")
    #expect(editor.dirty)
    #expect(!editor.hasPendingProposals)
  }
}

@MainActor @Test func reviewWithLocalEdits() throws {
  try withProposal { editor, proposal, url in
    let base = proposal.base
    try editor.apply(base.renamed(base.document.id, to: "Local"))
    try editor.accept(proposal)
    #expect(editor.dirty)
    #expect(editor.project?.name == "Local")
    #expect(editor.project?.diagrams.first?.name == "Two")
    #expect(try Data(contentsOf: url) == base.encoded())
  }
}

@MainActor @Test func conflictAndDiscard() throws {
  try withProposal { editor, proposal, url in
    let base = proposal.base
    try editor.apply(base.renamed(base.diagrams[0].id, to: "Three"))
    #expect(throws: ProjectFile.Failure.conflict) { try editor.accept(proposal) }
    #expect(editor.hasPendingProposals)
    editor.discardProposal(proposal)
    #expect(!editor.hasPendingProposals)
    #expect(editor.project?.diagrams.first?.name == "Three")
    #expect(try Data(contentsOf: url) == base.encoded())
  }
}

@MainActor @Test func proposalLifetime() throws {
  try withProposal { editor, proposal, url in
    let other = try ProjectFile(url)
    try other.update { try $0.renamed($0.document.id, to: "Updated") }
    try other.save()
    editor.refresh()
    #expect(editor.hasPendingProposals)
    #expect(editor.project?.name == "Updated")
    editor.discardProject()
    #expect(!editor.hasPendingProposals)
    editor.reset(other.project, file: other)
    #expect(!editor.hasPendingProposals)
  }
}

@MainActor @Test func observeModeDeniesProposal() throws {
  try withProposal { editor, proposal, url in
    editor.agentMode = .observe
    editor.discardProposal(proposal)
    let request: JSONObject = try [
      "action": "apply", "path": url.resolvingSymlinksInPath().path, "propose": true,
      "base": proposal.base.revisionHash, "document": proposal.candidate.object,
    ]
    do {
      _ = try editor.handleSession(request)
      Issue.record("Expected read_only")
    } catch {
      #expect(String(describing: error) == "read_only")
    }
    #expect(!editor.hasPendingProposals)
    #expect(try Data(contentsOf: url) == proposal.base.encoded())
  }
}

@MainActor @Test func emptyWindowIgnoresRequestsForOtherSessions() throws {
  let editor = Editor()
  for action in ["context", "proposal.list", "proposal.inspect", "apply"] {
    let reply = try editor.handleSession(["action": action, "path": "/Demo.ot"])
    #expect(reply.isEmpty)
  }
}

@Test func groupClassWithItsViewWithoutLosingDetails() throws {
  let base = try Project.empty().addingDiagram("Domain", kind: .class)
  let next = try base.adding("Order", kind: "class", in: base.diagrams[0].id)
  let changes = try base.changes(to: next)
  let groups = ChangeSummary.grouped(changes)
  #expect(groups.count == 1)
  let group = try #require(groups.first)
  #expect(group.count == 2)
  var summary = ChangeSummary()
  try summary.indexNames(next.object)
  #expect(summary.title(group[0]) == "Класс Order")
  #expect(summary.title(group[1]).contains("Domain"))
  #expect(ChangeSummary.grouped(try next.changes(to: base)).count == 1)
}

@MainActor @Test func distinguishLocalAndRemoteFeedback() {
  let discussion = Discussion()
  let local = Feedback.Message(review: nil, decision: nil, text: "OK", chat: nil)
  #expect(discussion.deliveryStatus(local) == "Сохранено локально")
  var remote = Feedback.Message(review: nil, decision: nil, text: "OK", chat: UUID())
  #expect(discussion.deliveryStatus(remote) == "Не доставлено в Orca")
  discussion.sending.insert(remote.id)
  #expect(discussion.deliveryStatus(remote) == "Отправляется в Orca")
  discussion.sending.remove(remote.id)
  remote.uncertain = true
  #expect(discussion.deliveryStatus(remote) == "Доставка не подтверждена")
  remote.sent = true
  #expect(discussion.deliveryStatus(remote) == "Отправлено в Orca")
}
