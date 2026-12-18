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

extension Editor {
  func handleSession(_ body: JSONObject) throws -> JSONObject {
    let command = body["action"] as? String
    if command == "context" {
      guard let project, let file else { return [:] }
      var result: JSONObject = [
        "path": file.url.path, "project": project.name, "dirty": dirty, "history": recordHistory,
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
      if let id = selection ?? selectedConnection ?? selectedNote {
        result["selection"] = [["id": id.uuidString, "name": selectedName]]
      } else {
        result["selection"] = [String]()
      }
      return result
    }
    guard let project, let file, body["path"] as? String == file.url.path else {
      throw ProjectError("session_unavailable")
    }
    guard action == nil, properties == nil, renaming == nil, editingDiagram == nil,
      captionEdit == nil,
      !showHistory, NSApp.keyWindow?.firstResponder is NSTextView == false,
      NSEvent.pressedMouseButtons == 0
    else { throw ProjectError("project_locked") }
    guard agentMode != .observe, !readOnly else { throw ProjectError("read_only") }
    var result: JSONObject = ["ok": true, "warnings": [String]()]
    let options = body["options"] as? [String: String] ?? [:]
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
    case "history.checkpoint":
      guard let name = options["--name"] else { throw ProjectError("Missing name") }
      try checkpoint(name)
    case "proposal.reject":
      guard agentMode == .direct, let key = options["--id"], let id = UUID(uuidString: key) else {
        throw ProjectError("Reject in editor")
      }
      try file.withWriter { try file.history.dismiss(id) }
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
        let proposal = try file.withWriter {
          try file.history.propose(project, candidate, summary: summary, warnings: warnings)
        }
        result["proposal"] = proposal.id.uuidString
        pendingProposals = true
      } else {
        try commitReviewed(candidate, summary: summary, source: "agent")
        result["applied"] = true
        result["revision"] = try candidate.revisionHash
      }
    default: throw ProjectError("Unsupported session action")
    }
    return result
  }

  func checkpoint(_ name: String) throws {
    guard let file, let project, !readOnly else { throw ProjectError("read_only") }
    try file.withWriter {
      try file.history.record(project, project, source: "gui", summary: name, checkpoint: true)
    }
  }

  func commitReviewed(_ candidate: Project, summary: String, source: String, accepting: UUID? = nil)
    throws
  {
    guard let file, let project, !readOnly, candidate.document.id == project.document.id else {
      throw ProjectError("read_only")
    }
    let record = recordHistory || source == "restore" || accepting != nil
    // Do not save unrelated unsaved work. For a clean document finish the write
    // before changing the canvas or registering undo.
    if dirty {
      if record {
        try file.withWriter {
          try file.history.record(
            project, candidate, source: source, summary: summary, accepting: accepting
          ) {
            try apply(candidate, restoring: UUID())
          }
        }
      } else {
        try apply(candidate, restoring: UUID())
      }
    } else {
      try file.update { _ in candidate }
      do {
        try file.save(
          source: source, summary: summary, historyEnabled: record, accepting: accepting)
      } catch {
        file.cancel()
        throw error
      }
      try apply(candidate, restoring: UUID(), alreadySaved: true)
    }
    undoManager?.setActionName(summary)
  }
}
