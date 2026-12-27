import OverThinkCore
import SwiftUI

enum Orca {
  struct Chat: Identifiable, Sendable {
    let id: UUID
    let label: String
  }
  static func run(_ args: [String]) async throws -> Data {
    try await Task.detached {
      let p = Process()
      let pipe = Pipe()
      p.executableURL = URL(fileURLWithPath: "/Applications/Orca.app/Contents/Resources/bin/orca")
      p.arguments = args + ["--environment", "local", "--json"]
      p.standardOutput = pipe
      p.standardError = FileHandle.nullDevice
      try p.run()
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      guard p.terminationStatus == 0, try jsonObject(data)["ok"] as? Bool == true else {
        throw ProjectError("Orca: запрос не подтверждён")
      }
      return data
    }.value
  }
  static func open(_ path: String) async throws {
    _ = try await run(["worktree", "activate", "--worktree", "path:" + path])
  }
  static func chats(_ path: String) async throws -> [Chat] {
    let data = try await run(["agent", "list", "--worktree", "path:" + path])
    let result = try jsonObject(data)["result"] as? JSONObject
    return (result?["agents"] as? [JSONObject] ?? []).compactMap { row in
      guard row["kind"] as? String == "chat", let raw = row["orcaSessionId"] as? String,
        let id = UUID(uuidString: raw)
      else { return nil }
      return Chat(
        id: id, label: (row["title"] as? String ?? "Orca") + " · " + String(raw.prefix(8)))
    }
  }
}

@MainActor @Observable final class Discussion {
  private struct Approval: Codable {
    let message: Feedback.Message
    let revision: String
  }
  struct Drafts: Codable {
    var choices = [UUID: Int]()
    var text = [UUID: String]()
    var notes = [UUID: String]()
    var comments = [UUID: String]()
  }
  var drafts = Drafts()
  var records = [ReviewRecord]()
  var history = Feedback()
  var sending = Set<UUID>()
  private var modified: Date?
  var requestedComment: UUID?
  var current: UUID?
  var questions: [ReviewRecord.Question] {
    let submitted = Set(history.messages.flatMap { $0.questions ?? [] })
    return records.filter { !resolved($0.id) }.flatMap(\.questions).filter {
      !submitted.contains($0.id)
    }
  }
  var hasQuestions: Bool { !questions.isEmpty }
  func resolved(_ id: UUID) -> Bool {
    history.messages.contains { $0.review == id && $0.decision != nil }
  }
  func answer(_ q: ReviewRecord.Question) -> String? {
    if let index = drafts.choices[q.id], q.options.indices.contains(index) {
      return q.options[index]
    }
    guard q.options.isEmpty || drafts.choices[q.id] == -1, let text = drafts.text[q.id],
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return text
  }
  var answers: [String] {
    questions.compactMap { q in answer(q).map { "[\(q.id)] \(q.title): \($0)" } }
  }
  func persist(_ item: LibrarySession) throws {
    try JSONEncoder().encode(drafts).write(
      to: item.directory.appending(path: "answers.json"), options: .atomic)
  }
  func reload(_ item: LibrarySession, editor: Editor) throws {
    let date = try item.inbox.resourceValues(forKeys: [.contentModificationDateKey])
      .contentModificationDate
    if modified == nil {
      let url = item.directory.appending(path: "answers.json")
      if FileManager.default.fileExists(atPath: url.path) {
        drafts = try JSONDecoder().decode(Drafts.self, from: Data(contentsOf: url))
      }
      history = try item.history()
      let prepared = item.directory.appending(path: "approval.json")
      if FileManager.default.fileExists(atPath: prepared.path) {
        let approval = try JSONDecoder().decode(Approval.self, from: Data(contentsOf: prepared))
        if !history.messages.contains(where: { $0.id == approval.message.id }) {
          let revision = try item.projectFile().project.revisionHash
          if revision == approval.revision {
            history.messages.append(approval.message)
            try history.save(item)
          } else if revision != approval.message.revision {
            throw ProjectError("Не удалось подтвердить ревизию после сбоя сохранения")
          }
        }
        try FileManager.default.removeItem(at: prepared)
      }
    }
    guard modified == nil || date != modified else { return }
    let next = try item.records()
    editor.proposals = try next.compactMap { r in
      guard let data = r.candidate, !resolved(r.id) else { return nil }
      let candidate = try Project(data: data)
      return try PendingProposal(
        id: r.id, date: r.date, summary: r.summary, base: Project(data: r.base),
        candidate: candidate,
        warnings: candidate.diagrams.flatMap {
          try OverThinkCore.Preview(project: candidate, diagram: $0).warnings
        })
    }
    records = next
    modified = date
  }
  func submit(
    _ editor: Editor, proposal: PendingProposal? = nil, decision: String? = nil,
    comment: UUID? = nil, diagram: UUID? = nil, review: UUID? = nil
  ) throws {
    guard let item = editor.library, try LibrarySession.load(item.id) == item, item.archived == nil,
      try item.history().messages.map(\.id) == history.messages.map(\.id)
    else { throw ProjectError("Session changed") }
    var parts = ["OverThink · \(item.name) · \(item.id)"]
    if let comment {
      guard let text = drafts.comments[comment],
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { return }
      parts.append("Комментарий [\(comment)]: \(text)")
    } else {
      if let proposal, let decision {
        parts.append("\(decision) · \(proposal.summary) [\(proposal.id)]")
        if let note = drafts.notes[proposal.id] { parts.append(note) }
      }
      parts += answers
    }
    guard parts.count > 1 else { return }
    var message = Feedback.Message(
      review: proposal?.id ?? review, decision: decision, text: parts.joined(separator: "\n"),
      chat: item.chat
    )
    let answered = questions.filter { answer($0) != nil }
    message.questions = comment == nil ? answered.map(\.id) : []
    message.target = comment
    message.diagram = diagram ?? editor.current
    message.revision = try editor.project?.revisionHash
    var updated = history
    updated.messages.append(message)
    if let proposal, decision == "Approve" {
      let prepared = item.directory.appending(path: "approval.json")
      guard let project = editor.project else { throw ProjectError("No project") }
      let merged = try project.merging(from: proposal.base, to: proposal.candidate)
      let approval = try Approval(message: message, revision: merged.revisionHash)
      try JSONEncoder().encode(approval).write(to: prepared, options: .withoutOverwriting)
      do { try editor.accept(proposal) } catch {
        try FileManager.default.removeItem(at: prepared)
        throw error
      }
      modified = nil
    }
    try updated.save(item)
    history = updated
    if decision == "Approve" {
      try FileManager.default.removeItem(at: item.directory.appending(path: "approval.json"))
    }
    if let proposal {
      if decision == "Reject" { editor.discardProposal(proposal) }
      drafts.notes[proposal.id] = nil
      current = nil
    }
    if let comment {
      drafts.comments[comment] = nil
    } else {
      for q in answered {
        drafts.choices[q.id] = nil
        drafts.text[q.id] = nil
      }
    }
    try persist(item)
    if item.chat != nil { deliver(message, editor: editor, item: item) }
  }
  func deliver(_ message: Feedback.Message, editor: Editor, item: LibrarySession) {
    guard let chat = message.chat ?? item.chat, chat == item.chat, let path = item.worktree,
      !message.sent, sending.insert(message.id).inserted
    else { return }
    Task {
      defer { sending.remove(message.id) }
      do {
        guard try await Orca.chats(path).contains(where: { $0.id == chat }),
          editor.discussion === self, editor.library == item,
          try LibrarySession.load(item.id) == item,
          let index = history.messages.firstIndex(where: { $0.id == message.id })
        else { throw ProjectError("Выберите исходный чат Orca") }
        history.messages[index].uncertain = true
        try history.save(item)
        _ = try await Orca.run([
          "agent", "send", "orca_session_id:" + chat.uuidString.lowercased(),
          message.text + "\nMessage ID: " + message.id.uuidString,
        ])
        var fresh = try item.history()
        guard let i = fresh.messages.firstIndex(where: { $0.id == message.id }) else { return }
        fresh.messages[i].sent = true
        fresh.messages[i].uncertain = false
        try fresh.save(item)
        history = fresh
        if editor.library?.id == item.id { editor.discussion.history = fresh }
      } catch { editor.error = errorMessage(error) }
    }
  }
}

extension Editor {
  func openComment(_ target: UUID) {
    guard library != nil else { return }
    discussion.requestedComment = target
    showProposals = true
  }
}

extension Discussion {
  func deliveryStatus(_ message: Feedback.Message) -> String {
    if sending.contains(message.id) { return "Отправляется в Orca" }
    if message.sent { return "Отправлено в Orca" }
    if message.uncertain { return "Доставка не подтверждена" }
    return message.chat == nil ? "Сохранено локально" : "Не доставлено в Orca"
  }
}

extension Feedback.Message {
  var displayText: String {
    guard text.hasPrefix("OverThink · "), let header = text.firstIndex(of: "\n") else {
      return text
    }
    let body = String(text[text.index(after: header)...])
    if let decision, body.hasPrefix(decision + " · ") {
      let label = decision == "Approve" ? "Принято" : "Отклонено"
      return label + body.dropFirst(decision.count)
    }
    return body
  }
}
