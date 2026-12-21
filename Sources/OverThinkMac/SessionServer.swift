import OverThinkCore
import SwiftUI

enum AgentMode: String, CaseIterable {
  case observe = "Read only"
  case review = "Proposals"
  case direct = "Direct editing"
}

@MainActor
final class SessionServer {
  static let shared = SessionServer()
  weak var editor: Editor?
  private var port: DispatchSourceRead?
  func stop() {
    port?.cancel()
    port = nil
  }
  func start(_ editor: Editor) {
    self.editor = editor
    guard port == nil else { return }
    do {
      port = try SessionPort.listenForRequests { bytes in
        do {
          guard let editor = SessionServer.shared.editor else {
            throw ProjectError("session_unavailable")
          }
          return try jsonData(editor.handleSession(jsonObject(bytes)))
        } catch {
          let message =
            (error as? ProjectFile.Failure).map {
              $0 == .conflict ? "revision_conflict" : "project_locked"
            } ?? String(describing: error)
          return (try? jsonData(["error": message])) ?? Data()
        }
      }
    } catch { editor.error = localized("Session unavailable") }
  }
}

struct PendingProposal: Identifiable {
  var id = UUID()
  var date = Date()
  let summary: String
  let base: Project
  let candidate: Project
  let warnings: [String]
}

extension Editor {
  func handleSession(_ body: JSONObject) throws -> JSONObject {
    let command = body["action"] as? String
    // The transport broadcasts to every editor, including empty welcome windows.
    guard let project, let file else { return [:] }
    if command == "context" {
      var result: JSONObject = [
        "path": file.url.path, "project": project.name, "dirty": dirty, "protocol": 2,
        "mode": agentMode.rawValue,
      ]
      if project.unknownField == nil {
        result["document"] = try project.object
        result["revision"] = try project.revisionHash
      }
      if let diagram {
        result["diagram"] = [
          "name": diagram.name, "id": diagram.id.uuidString, "type": diagram.type.rawValue,
        ]
      }
      if !group.isEmpty {
        let objects = elements + (diagram?.notes ?? []).map { (id: $0.id, name: $0.text) }
        result["selection"] = objects.filter { group.contains($0.id) }.map {
          ["id": $0.id.uuidString, "name": $0.name]
        }
      } else if let id = selection ?? selectedConnection ?? selectedNote {
        result["selection"] = [["id": id.uuidString, "name": selectedName]]
      } else {
        result["selection"] = [String]()
      }
      return result
    }
    guard body["path"] as? String == file.url.path else {
      throw ProjectError("session_unavailable")
    }
    if command == "proposal.list" {
      let items: [JSONObject] = try proposals.map { p in
        [
          "id": p.id.uuidString, "date": p.date.timeIntervalSinceReferenceDate,
          "summary": p.summary, "warnings": p.warnings,
          "base": try p.base.revisionHash, "candidate": try p.candidate.revisionHash,
        ]
      }
      return ["result": items]
    }
    if command == "proposal.inspect" {
      guard let key = body["id"] as? String,
        let proposal = proposals.first(where: { $0.id == UUID(uuidString: key) })
      else { throw ProjectError("Unknown proposal") }
      return try ["base": proposal.base.object, "candidate": proposal.candidate.object]
    }
    guard agentMode != .observe, !readOnly else { throw ProjectError("read_only") }
    guard sectionEdit == nil, action == nil, properties == nil, renaming == nil,
      editingDiagram == nil,
      captionEdit == nil,
      !showProposals, NSApp.keyWindow?.firstResponder is NSTextView == false,
      NSEvent.pressedMouseButtons == 0
    else { throw ProjectError("project_locked") }
    var result: JSONObject = ["ok": true, "warnings": [String]()]
    switch command {
    case "diagram.activate":
      guard let s = body["selector"] as? String else { throw ProjectError("Missing diagram") }
      current = try project.select(s).id
      fit()
    case "selection.set", "element.reveal":
      guard let key = body["selector"] as? String, let id = UUID(uuidString: key),
        elements.contains(where: { $0.id == id })
          || diagram?.containers?.contains(where: { $0.id == id }) == true
      else { throw ProjectError("Unknown element") }
      selection = id
      if command == "element.reveal" { reveal(id) }
    case "apply":
      guard let data = body["document"] as? JSONObject,
        let base = body["base"] as? String, try project.revisionHash == base
      else { throw ProjectFile.Failure.conflict }
      let candidate = try Project(data: jsonData(data))
      guard candidate.document.id == project.document.id, candidate.unknownField == nil else {
        throw ProjectError("Unrelated document")
      }
      let summary = body["summary"] as? String ?? "Agent"
      let warnings = try candidate.diagrams.flatMap {
        try OverThinkCore.Preview(project: candidate, diagram: $0).warnings
      }
      if agentMode == .review || body["propose"] as? Bool == true {
        var proposal = PendingProposal(
          summary: summary, base: project, candidate: candidate, warnings: warnings)
        if let library {
          let record = try ReviewRecord(summary: summary, base: project, candidate: candidate)
          try library.publish(record)
          proposal.id = record.id
          proposal.date = record.date
        }
        proposals.insert(proposal, at: 0)
        result["proposal"] = proposal.id.uuidString
      } else {
        try commitReviewed(candidate, summary: summary)
        result["applied"] = true
        result["revision"] = try candidate.revisionHash
      }
    default: throw ProjectError("Unsupported session action")
    }
    return result
  }

  func discardProposal(_ proposal: PendingProposal) {
    proposals.removeAll { $0.id == proposal.id }
  }

  func accept(_ proposal: PendingProposal) throws {
    guard let project, proposals.contains(where: { $0.id == proposal.id }) else {
      throw ProjectError("Unknown proposal")
    }
    let merged = try project.merging(from: proposal.base, to: proposal.candidate)
    for diagram in merged.diagrams {
      _ = try OverThinkCore.Preview(project: merged, diagram: diagram)
    }
    try commitReviewed(merged, summary: proposal.summary)
    discardProposal(proposal)
  }

  private func commitReviewed(_ candidate: Project, summary: String) throws {
    guard let file, let project, !writeProtected, candidate.document.id == project.document.id
    else {
      throw ProjectError("read_only")
    }
    // Do not save unrelated unsaved work. For a clean document finish the write
    // before changing the canvas or registering undo.
    if dirty {
      try apply(candidate, restoring: UUID())
    } else {
      try file.update { _ in candidate }
      do {
        try file.save()
      } catch {
        file.cancel()
        throw error
      }
      try apply(candidate, restoring: UUID(), alreadySaved: true)
    }
    undoManager?.setActionName(summary)
  }
}
