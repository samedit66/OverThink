import Foundation
import OverThinkCore

@MainActor var operationSchema: JSONObject {
  let variants = Project.operations.map { op -> JSONObject in
    var props: JSONObject = ["op": ["const": op], "ref": ["type": "string"]]
    for key in Project.operationKeys[op] ?? [] {
      switch key {
      case "id", "class", "owner", "from", "to", "diagram", "before", "after", "fragment",
        "operation":
        props[key] = [
          "oneOf": [
            ["type": "string"],
            [
              "type": "object", "required": ["ref"], "properties": ["ref": ["type": "string"]],
              "additionalProperties": false,
            ],
          ]
        ]
      case "fields": props[key] = ["type": "object"]
      case "root", "packages", "pinned", "cascade": props[key] = ["type": "boolean"]
      case "branch", "index": props[key] = ["type": "integer", "minimum": 0]
      case "x", "y", "lineWidth", "width", "height": props[key] = ["type": "number"]
      default: props[key] = ["type": "string"]
      }
    }
    return [
      "type": "object", "required": ["op"], "properties": props, "additionalProperties": false,
    ]
  }
  return [
    "type": "object", "required": ["version", "operations"], "additionalProperties": false,
    "properties": [
      "version": ["const": 1], "summary": ["type": "string"], "baseRevision": ["type": "string"],
      "operations": ["type": "array", "minItems": 1, "items": ["oneOf": variants]],
    ],
  ]
}
@MainActor let responseSchema: JSONObject = [
  "type": "object", "required": ["ok", "warnings"],
  "properties": [
    "ok": ["type": "boolean"], "warnings": ["type": "array"], "revision": ["type": "string"],
    "error": ["type": "object", "required": ["code", "message", "retryable"]],
  ],
]

struct Command {
  let name: String
  var options = [String: String]()
  var path: String?
  let flags: Set<String> = [
    "--active", "--stdin", "--strict", "--all", "--packages", "--transparent", "--root",
    "--cascade", "--dry-run", "--propose", "--no-history", "--full",
  ]
  init(_ args: [String]) throws {
    var rest = args[...]
    guard let group = rest.popFirst() else { throw ProjectError(usage) }
    var parts = [group]
    if [
      "project", "diagram", "element", "member", "relation", "sequence", "style", "container",
      "session", "selection", "proposal", "history",
    ].contains(group) {
      guard let action = rest.popFirst() else { throw ProjectError(usage) }
      parts.append(action)
      if group == "sequence" {
        guard let verb = rest.popFirst() else { throw ProjectError(usage) }
        parts.append(verb)
      }
    }
    name = parts.joined(separator: ".")
    guard
      Project.operations.contains(name)
        || [
          "project.create", "project.inspect", "project.open", "diagram.list", "diagram.inspect",
          "diagram.activate", "element.list", "element.inspect", "element.references",
          "element.reveal", "member.list", "style.list", "style.inspect", "validate", "render",
          "export", "session.list", "session.inspect", "selection.inspect", "selection.set",
          "apply", "history.list", "history.inspect", "history.restore", "history.revert",
          "history.checkpoint", "history.export", "history.prune", "diff", "proposal.list",
          "proposal.inspect", "proposal.accept", "proposal.reject",
        ].contains(name)
    else { throw ProjectError(usage) }
    if let first = rest.first, !first.hasPrefix("--") { path = rest.popFirst() }
    while let key = rest.popFirst() {
      guard key.hasPrefix("--"), options[key] == nil else { throw ProjectError(usage) }
      if flags.contains(key) {
        options[key] = "true"
        continue
      }
      guard let value = rest.popFirst(), !value.hasPrefix("--") else { throw ProjectError(usage) }
      options[key] = value
    }
    if !Project.operations.contains(name) {
      let edit = "revision summary dry-run propose no-history"
      let permitted: [String: String] = [
        "project.create": "name dry-run no-history", "project.inspect": "full diagram",
        "diagram.list": "diagram", "diagram.inspect": "diagram",
        "diagram.activate": "diagram", "element.list": "diagram", "element.inspect": "id",
        "element.references": "id", "element.reveal": "id",
        "selection.set": "id", "member.list": "class", "style.inspect": "name",
        "validate": "strict diagram",
        "render": "output diagram scale transparent margin",
        "export": "diagram output all format selection",
        "apply": "stdin file " + edit, "history.list": "diagram source",
        "history.checkpoint": "name", "history.inspect": "revision",
        "history.restore": edit, "history.revert": edit, "history.export": "revision output",
        "history.prune": "keep",
        "diff": "from to against diagram output", "proposal.inspect": "id",
        "proposal.accept": "id dry-run revision", "proposal.reject": "id",
      ]
      let allowed = Set(
        (permitted[name] ?? "").split(separator: " ").map { "--" + $0 } + ["--active"])
      guard Set(options.keys).isSubset(of: allowed) else { throw ProjectError(usage) }
    }
    guard !(has("no-history") && has("propose")) else { throw ProjectError(usage) }
    guard !(has("active") && path != nil), !(has("dry-run") && has("propose")) else {
      throw ProjectError(usage)
    }
  }
  func has(_ key: String) -> Bool { options["--" + key] != nil }
  func require(_ key: String) throws -> String {
    guard let value = options["--" + key] else { throw ProjectError("Missing --" + key) }
    return value
  }
  func operation() throws -> JSONObject {
    var op: JSONObject = ["op": name]
    for (flag, value) in options {
      let key = String(flag.dropFirst(2))
      switch key {
      case "active", "dry-run", "propose", "no-history", "revision", "summary": continue
      case "fields": op[key] = try jsonObject(Data(value.utf8))
      case "x", "y", "width", "height", "line-width":
        guard let n = Double(value), n.isFinite else { throw ProjectError(usage) }
        op[key == "line-width" ? "lineWidth" : key] = n
      case "branch", "index":
        guard let n = Int(value), n >= 0 else { throw ProjectError(usage) }
        op[key] = n
      case "pinned":
        guard let b = Bool(value) else { throw ProjectError(usage) }
        op[key] = b
      case "new-name": op["newName"] = value
      case "root", "packages", "cascade": op[key] = true
      case "diagram", "id", "type", "name", "owner", "class", "from", "to", "package", "condition",
        "label", "operation", "mode", "nesting", "selection", "before", "after", "fragment",
        "visibility", "details", "style", "fill", "stroke", "text", "ref":
        op[key] = value
      default: throw ProjectError(usage)
      }
    }
    if name.hasSuffix(".create"), name != "style.create", name != "sequence.branch.create",
      op["ref"] == nil
    {
      op["ref"] = "created"
    }
    return op
  }

  func run() throws -> JSONObject {
    var response: JSONObject = ["ok": true, "warnings": [String]()]
    let session = try SessionPort.request(["action": "context"]) ?? [:]
    let livePath = session["path"] as? String
    if name == "session.list" {
      response["result"] = livePath == nil ? [] : [session.filter { $0.key != "document" }]
      return response
    }
    let active = has("active") || name == "session.inspect" || name == "selection.inspect"
    guard let target = active ? livePath : path else {
      throw ProjectError(active ? "session_unavailable" : usage)
    }
    let url = URL(fileURLWithPath: target).resolvingSymlinksInPath().standardizedFileURL
    let live = livePath == url.path
    if live, has("no-history") {
      throw ProjectError("Use editor history settings for live sessions")
    }
    func request(_ body: JSONObject) throws -> JSONObject {
      guard live,
        let reply = try SessionPort.request(body.merging(["path": url.path]) { _, v in v })
      else { throw ProjectError("session_unavailable") }
      return reply
    }
    if ["selection.set", "diagram.activate", "element.reveal"].contains(name) {
      return try request([
        "action": name, "selector": require(name == "diagram.activate" ? "diagram" : "id"),
      ])
    }
    if ["session.inspect", "selection.inspect"].contains(name) {
      response["result"] = session.filter { $0.key != "document" }
      return response
    }
    if name == "project.create" {
      guard !has("active"), !has("propose") else { throw ProjectError(usage) }
      let p = try Project.empty(named: require("name"))
      if !has("dry-run") {
        try p.encoded().write(to: url, options: .withoutOverwriting)
        if !has("no-history") {
          let f = try ProjectFile(url)
          try f.withWriter { try f.history.record(p, p, source: "cli", summary: "Create") }
        }
      }
      response["revision"] = try p.revisionHash
      response["result"] = try p.object
      return response
    }
    let file = try ProjectFile(url)
    let project: Project
    if live, let data = session["document"] {
      project = try Project(data: jsonData(data))
    } else {
      project = file.project
    }
    response["project"] = project.name
    let revision =
      try project.unknownField == nil ? project.revisionHash : digest(Data(contentsOf: url))
    response["revision"] = revision
    if let unknown = project.unknownField {
      response["warnings"] = ["Read-only: unknown field " + unknown]
    }
    var h: History { file.history }
    let diagram = options["--diagram"]
    var proposed: Project?
    var summary = options["--summary"] ?? name
    var expected = options["--revision"]
    var accepted: UUID?
    var prepared: TransactionResult?
    switch name {
    case "project.open":
      try openProject(file)
      return response
    case "render", "export":
      let output = try exportOutput(name, project, options)
      response["output"] = output.output
      response["warnings"] = (response["warnings"] as? [String] ?? []) + output.warnings
      return response
    case "project.inspect", "diagram.list", "diagram.inspect", "element.list", "element.inspect",
      "element.references", "member.list", "style.list", "style.inspect", "validate":
      try inspect(project, &response)
      response["locked"] = file.isLocked && !live
      response["live"] = live
      return response
    case "history.list":
      response["bytes"] = try h.bytes
      let d = try diagram.map { try project.select($0).id }
      response["result"] = try encoded(
        h.entries.filter { item in
          (d.map { item.diagrams.contains($0) } ?? true)
            && (options["--source"].map { $0 == item.source } ?? true)
        })
      return response
    case "history.inspect", "history.export", "history.restore", "history.revert":
      let key = try require("revision")
      expected = nil
      let item = try h.entry(key)
      let saved = try h.load(item.snapshot)
      if name == "history.inspect" {
        response["result"] = try saved.object
        return response
      }
      if name == "history.export" {
        try saved.encoded().write(
          to: URL(fileURLWithPath: require("output")), options: .withoutOverwriting)
        return response
      }
      proposed = try name == "history.restore" ? saved : h.reverting(key, in: project)
      summary += " " + key
    case "history.checkpoint", "history.prune", "proposal.reject":
      guard !has("dry-run"), !has("propose") else { throw ProjectError(usage) }
      if live { return try request(["action": name, "options": options]) }
      try file.withWriter {
        if name == "history.checkpoint" {
          try h.record(project, project, source: "cli", summary: require("name"), checkpoint: true)
        } else if name == "history.prune" {
          guard let n = Int(try require("keep")) else { throw ProjectError(usage) }
          try h.prune(keeping: n)
        } else {
          guard let id = UUID(uuidString: try require("id")) else { throw ProjectError(usage) }
          try h.dismiss(id)
        }
      }
      return response
    case "diff":
      let before = try options["--from"].map { try h.version($0) } ?? project
      let after =
        try options["--against"].map { try ProjectFile(URL(fileURLWithPath: $0)).project }
        ?? options["--to"].map { try h.version($0) } ?? project
      response["result"] = try encoded(before.changes(to: after))
      if let output = options["--output"] {
        try before.comparison(to: after, selector: diagram).write(
          to: URL(fileURLWithPath: output), options: .withoutOverwriting)
      }
      return response
    case "proposal.list":
      response["result"] = try encoded(h.proposals)
      return response
    case "proposal.inspect", "proposal.accept":
      let key = try require("id")
      guard let proposal = try h.proposals.first(where: { $0.id == UUID(uuidString: key) }) else {
        throw ProjectError("Unknown proposal")
      }
      let base = try h.load(proposal.base)
      let candidate = try h.load(proposal.candidate)
      if name == "proposal.inspect" {
        response["result"] = try encoded(base.changes(to: candidate))
        return response
      }
      if live { throw ProjectError("Accept in editor") }
      proposed = try project.merging(from: base, to: candidate)
      accepted = proposal.id
      summary = proposal.summary
    default:
      let ops: [JSONObject]
      if name == "apply" {
        guard has("stdin") != has("file") else { throw ProjectError(usage) }
        let data =
          try has("stdin")
          ? FileHandle.standardInput.readDataToEndOfFile()
          : Data(contentsOf: URL(fileURLWithPath: require("file")))
        let body = try jsonObject(data)
        guard Set(body.keys).isSubset(of: ["version", "operations", "baseRevision", "summary"]),
          body["baseRevision"] == nil || body["baseRevision"] is String,
          body["version"] as? Int == 1, let items = body["operations"] as? [JSONObject]
        else {
          throw ProjectError("Invalid transaction")
        }
        ops = items
        if let base = body["baseRevision"] as? String {
          guard expected == nil || expected == base else { throw ProjectFile.Failure.conflict }
          expected = base
        }
        summary = body["summary"] as? String ?? summary
      } else {
        ops = try [operation()]
      }
      let base: Project
      if let expected, expected != revision {
        guard let prior = try? h.version(expected) else { throw ProjectFile.Failure.conflict }
        base = prior
      } else {
        base = project
      }
      let tx = try base.transaction(ops)
      if expected == nil || expected == revision { prepared = tx }
      proposed =
        try expected == nil || expected == revision
        ? tx.project : project.merging(from: base, to: tx.project)
      response["refs"] = tx.refs
      expected = revision
    }
    guard let next = proposed, project.unknownField == nil, next.document.id == project.document.id
    else { throw ProjectError("Read-only or unrelated project") }
    guard expected == nil || expected == revision else { throw ProjectFile.Failure.conflict }
    let warnings =
      try prepared?.warnings
      ?? next.diagrams.flatMap { try Preview(project: next, diagram: $0).warnings }
    response["warnings"] = warnings
    response["result"] = try encoded(prepared?.changes ?? project.changes(to: next))
    response["applied"] = false
    if has("dry-run") { return response }
    if live {
      let reply = try request([
        "action": "apply", "base": revision, "document": next.object, "summary": summary,
        "propose": has("propose"),
      ])
      return response.merging(reply) { _, v in v }
    }
    if has("propose") {
      let proposal = try file.withWriter {
        try h.propose(project, next, summary: summary, warnings: warnings)
      }
      response["proposal"] = proposal.id.uuidString
      return response
    }
    try file.update { _ in next }
    try file.save(
      source: name.hasPrefix("history.") ? "restore" : "cli", summary: summary,
      historyEnabled: !has("no-history"), accepting: accepted)
    response["revision"] = try next.revisionHash
    response["applied"] = true
    return response
  }
}
