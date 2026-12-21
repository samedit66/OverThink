import Foundation
import OverThinkCore

enum MCP {
  static var tools: [JSONObject] {
    let string: JSONObject = ["type": "string"]
    let ops: JSONObject = ["type": "array", "items": ["type": "object"], "minItems": 1]
    let questions: JSONObject = [
      "type": "array", "minItems": 1,
      "items": [
        "type": "object", "required": ["title"],
        "properties": [
          "title": string, "detail": string, "target": string, "diagram": string,
          "options": [
            "type": "array",
            "items": [
              "type": "object", "required": ["label"],
              "properties": ["label": string, "operations": ops],
            ],
          ],
        ],
      ],
    ]
    func tool(_ name: String, _ info: String, _ keys: String, _ optional: String = "") -> JSONObject
    {
      let required = keys.split(separator: " ").map(String.init)
      var properties = JSONObject()
      for k in required + optional.split(separator: " ").map(String.init) {
        properties[k] = k == "operations" ? ops : k == "questions" ? questions : string
      }
      return [
        "name": name, "description": info,
        "inputSchema": [
          "type": "object", "additionalProperties": false, "required": required,
          "properties": properties,
        ],
      ]
    }
    return [
      tool(
        "list_sessions", "List local sessions including archive; filter by absolute worktree path.",
        "", "worktree"),
      tool(
        "create_session",
        "Create a session. Supply the caller's absolute Git worktree and exact Orca chat UUID if known. Defaults to server checkout.",
        "", "name worktree chat workspace"),
      tool("get_session", "Read model, revision and permissions by UUID.", "sessionId"),
      tool("rename_session", "Change display name only.", "sessionId name"),
      tool("archive_session", "Archive a session on explicit request.", "sessionId"),
      tool("reconcile_worktree", "Archive sessions only after Git confirms removal.", "worktree"),
      tool(
        "bind_worktree", "Bind to an existing absolute Git checkout; empty string detaches.",
        "sessionId worktree", "workspace"), tool("list_diagrams", "List diagram IDs.", "sessionId"),
      tool("get_diagram", "Read diagram and shared model.", "sessionId diagram"),
      tool(
        "create_diagram", "Propose adding a class, sequence, activity or useCase diagram.",
        "sessionId revision name type"),
      tool(
        "propose_changes",
        "Submit overthink transaction operations for GUI review. Question option operations preview against the candidate.",
        "sessionId revision summary operations", "questions"),
      tool(
        "ask_questions",
        "Ask without changing the model. target and diagram are UUIDs. Omit options for free text.",
        "sessionId revision summary questions"),
      tool(
        "get_feedback",
        "Read published discussions, decisions and submitted messages, never private drafts.",
        "sessionId"),
      tool("reply_to_comment", "Reply to a submitted message UUID.", "sessionId replyTo summary"),
    ]
  }
  static func call(_ name: String, _ a: JSONObject) throws -> Any {
    guard let tool = tools.first(where: { $0["name"] as? String == name }),
      let schema = tool["inputSchema"] as? JSONObject,
      let props = schema["properties"] as? JSONObject,
      let required = schema["required"] as? [String], required.allSatisfy({ a[$0] != nil }),
      a.keys.allSatisfy({ props[$0] != nil })
    else { throw ProjectError("Unknown tool or invalid arguments") }
    func text(_ key: String) throws -> String {
      guard let value = a[key] as? String,
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { throw ProjectError("Missing " + key) }
      return value
    }
    func uuid(_ value: Any?) throws -> UUID {
      guard let s = value as? String, let id = UUID(uuidString: s) else {
        throw ProjectError("Invalid UUID")
      }
      return id
    }
    let path = a["worktree"] as? String
    if let path, !path.isEmpty && !path.hasPrefix("/") {
      throw ProjectError("Expected absolute worktree")
    }
    if name == "list_sessions" {
      return try encoded(LibrarySession.list().filter { path == nil || $0.worktree == path })
    }
    if name == "reconcile_worktree" {
      guard let path, !path.isEmpty else { throw ProjectError("Missing worktree") }
      var ids = [String]()
      for var item in try LibrarySession.list()
      where item.archived == nil && item.worktree == path && item.removed {
        item.archived = "Worktree удалён"
        try item.save()
        ids.append(item.id.uuidString)
      }
      return ids
    }
    if name == "create_session" {
      let cwd = FileManager.default.currentDirectoryPath
      let auto = FileManager.default.fileExists(atPath: cwd + "/.git") ? cwd : nil
      return try encoded(
        LibrarySession.create(
          name: a["name"] as? String, worktree: path ?? auto, chat: a["chat"].map(uuid),
          workspace: a["workspace"] as? String))
    }
    var item = try LibrarySession.load(uuid(a["sessionId"]))
    let file = try item.projectFile()
    let project = file.project
    switch name {
    case "get_session":
      return try [
        "session": encoded(item), "revision": project.revisionHash, "document": project.object,
      ] as JSONObject
    case "list_diagrams":
      return project.diagrams.map {
        ["id": $0.id.uuidString, "name": $0.name, "type": $0.type.rawValue]
      }
    case "get_diagram":
      return try [
        "diagram": encoded(project.select(text("diagram"))),
        "model": encoded(project.document.model), "revision": project.revisionHash,
      ] as JSONObject
    case "get_feedback":
      let records = try item.records().map { r -> JSONObject in
        var obj = try encoded(r) as? JSONObject ?? [:]
        obj.removeValue(forKey: "base")
        obj.removeValue(forKey: "candidate")
        obj["proposal"] = r.candidate != nil
        obj["questions"] = try r.questions.map { q in
          try (encoded(q) as? JSONObject ?? [:]).filter { $0.key != "alternatives" }
        }
        return obj
      }
      return try ["reviews": records, "messages": encoded(item.history().messages)] as JSONObject
    default: break
    }
    guard item.archived == nil, item.mode != "Read only", project.unknownField == nil else {
      throw ProjectError("read_only")
    }
    if name == "archive_session" {
      item.archived = "Вручную"
      try item.save()
      return try encoded(item)
    }
    if name == "rename_session" || name == "bind_worktree" {
      if name == "rename_session" {
        item.name = try text("name")
      } else {
        guard let path else { throw ProjectError("Invalid path") }
        try item.bind(path.isEmpty ? nil : path)
        item.workspace = a["workspace"] as? String
      }
      try item.save()
      return try encoded(item)
    }
    if name == "reply_to_comment" {
      let id = try uuid(a["replyTo"])
      guard try item.history().messages.contains(where: { $0.id == id }) else {
        throw ProjectError("Unknown message")
      }
      let reply = try ReviewRecord(
        summary: text("summary"), base: project, candidate: nil, replyTo: id)
      try item.publish(reply)
      return ["id": reply.id.uuidString]
    }
    guard !file.isLocked, try text("revision") == project.revisionHash else {
      throw ProjectFile.Failure.conflict
    }
    var candidate: Project?
    if name == "create_diagram" {
      guard let kind = Diagram.Kind(rawValue: try text("type")) else {
        throw ProjectError("Invalid type")
      }
      candidate = try project.addingDiagram(text("name"), kind: kind)
    }
    if name == "propose_changes" {
      candidate = try project.transaction(a["operations"] as? [JSONObject] ?? []).project
    }
    let source = candidate ?? project
    let questions = try (a["questions"] as? [JSONObject] ?? []).map { q -> ReviewRecord.Question in
      guard let title = q["title"] as? String, !title.isEmpty else {
        throw ProjectError("Missing question")
      }
      let diagram = try q["diagram"].map(uuid)
      if let diagram { _ = try source.select(diagram.uuidString) }
      let options = q["options"] as? [JSONObject] ?? []
      let labels = try options.map { o in
        guard let label = o["label"] as? String, !label.isEmpty else {
          throw ProjectError("Missing option")
        }
        return label
      }
      guard Set(labels).count == labels.count else { throw ProjectError("Duplicate option") }
      return try ReviewRecord.Question(
        title: title, detail: q["detail"] as? String, target: q["target"].map(uuid),
        diagram: diagram, options: labels,
        alternatives: options.map { option in
          try (option["operations"] as? [JSONObject]).map {
            try source.transaction($0).project.encoded()
          }
        })
    }
    guard candidate != nil || !questions.isEmpty else { throw ProjectError("Missing questions") }
    let record = try ReviewRecord(
      summary: text(name == "create_diagram" ? "name" : "summary"), base: project,
      candidate: candidate, questions: questions)
    try item.publish(record)
    return ["id": record.id.uuidString, "applied": false] as JSONObject
  }
  static func serve() {
    while let line = readLine() {
      autoreleasepool {
        var response: JSONObject = ["jsonrpc": "2.0", "id": NSNull()]
        do {
          let req = try jsonObject(Data(line.utf8))
          guard let id = req["id"] else { return }
          response["id"] = id
          let params = req["params"] as? JSONObject ?? [:]
          switch req["method"] as? String {
          case "initialize":
            let version = params["protocolVersion"] as? String ?? ""
            response["result"] =
              [
                "protocolVersion": ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]
                  .contains(version) ? version : "2025-06-18",
                "capabilities": ["tools": JSONObject()],
                "serverInfo": ["name": "overthink", "version": try Installation().version()],
              ] as JSONObject
          case "ping": response["result"] = JSONObject()
          case "tools/list": response["result"] = ["tools": tools]
          case "tools/call":
            do {
              let result = try call(
                params["name"] as? String ?? "", params["arguments"] as? JSONObject ?? [:])
              response["result"] = [
                "content": [
                  ["type": "text", "text": String(decoding: try jsonData(result), as: UTF8.self)]
                ]
              ]
            } catch {
              response["result"] =
                [
                  "isError": true,
                  "content": [["type": "text", "text": String(describing: error)]],
                ] as JSONObject
            }
          default:
            response["error"] = ["code": -32601, "message": "Method not found"] as JSONObject
          }
        } catch {
          response["error"] = ["code": -32700, "message": String(describing: error)] as JSONObject
        }
        try? respond(response)
      }
    }
  }
}
