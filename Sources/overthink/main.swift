import Foundation
import OverThinkCore

let usage = """
  Usage: overthink GROUP ACTION FILE|--active [options] [--json]
         overthink mcp  (JSON-RPC over stdio, managed sessions)
         overthink apply FILE|--active (--file PATH | --stdin) [--dry-run | --propose]
         overthink schema document|operations|responses|capabilities
         overthink doctor | skill path|install|uninstall | --version
  Read: project inspect|open, diagram list|inspect, element list|inspect|references,
        member list, style list|inspect, session list|inspect, selection inspect|set
  Review: diff (--against FILE | --proposal UUID), proposal list|inspect
  Output: render, export, validate [--strict]
  Edit: project create, diagram activate, element reveal and
  \(Project.operations.map{$0.replacingOccurrences(of:".",with:" ")}.joined(separator:", "))
  Diagram types: class, sequence, useCase, activity
  Activity: initial, action, decision, merge, fork, join, timeEvent, final
            container create --type swimlane, relation create --type controlFlow [--label GUARD]
  Options: --diagram NAME|UUID --id UUID --name NAME --type TYPE --fields JSON
           --revision HASH --summary TEXT --dry-run --propose
  """

func encoded<T: Encodable>(_ value: T) throws -> Any {
  try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
}

func respond(_ obj: JSONObject) throws {
  FileHandle.standardOutput.write(try jsonData(obj) + Data([10]))
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["mcp"] {
  MCP.serve()
  exit(0)
}
do {
  let args = arguments.filter { $0 != "--json" }
  let json = arguments.contains("--json")
  let installation = Installation()
  if args.contains("--help") {
    print(usage)
    exit(0)
  }
  if args == ["--version"] {
    print("OverThink " + (try installation.version()))
    exit(0)
  }
  if args == ["doctor"] {
    try installation.doctor(json: json)
    exit(0)
  }
  if args.count == 2, args[0] == "skill" {
    try installation.manage(args[1])
    exit(0)
  }
  if args.count == 2, args[0] == "schema" {
    switch args[1] {
    case "document":
      guard let url = Bundle.module.url(forResource: "ot.schema", withExtension: "json") else {
        throw ProjectError("Missing schema")
      }
      FileHandle.standardOutput.write(try Data(contentsOf: url))
    case "operations": try respond(operationSchema)
    case "responses": try respond(responseSchema)
    case "capabilities":
      try respond([
        "document": 4, "protocol": 2, "operations": Project.operations, "session": true,
        "proposals": "session",
      ])
    default: throw ProjectError(usage)
    }
    exit(0)
  }
  let result = try Command(args).run()
  if json {
    try respond(result)
  } else {
    print(
      String(
        decoding: try JSONSerialization.data(
          withJSONObject: result, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
        as: UTF8.self))
  }
} catch {
  let message = String(describing: error)
  var code = "validation_failed"
  if let failure = error as? ProjectFile.Failure {
    code = failure == .conflict ? "revision_conflict" : "project_locked"
  } else if (error as? CocoaError)?.code == .fileReadNoSuchFile {
    code = "project_not_found"
  } else if message == usage || message.hasPrefix("Missing ")
    || message.hasPrefix("Invalid argument")
  {
    code = "invalid_arguments"
  } else if message.contains("Unsupported version") {
    code = "unsupported_version"
  } else if message.contains("Read-only") {
    code = "read_only"
  } else if message.contains("Unknown element") {
    code = "element_not_found"
  } else if message.contains("Select exactly") {
    code = "ambiguous_reference"
  } else if let known = [
    "revision_conflict", "project_locked", "session_unavailable", "dependency_conflict",
    "read_only", "diagram_not_found",
  ].first(where: { message.contains($0) }) {
    code = known
  }
  let retryable = ["project_locked", "revision_conflict", "session_unavailable"].contains(code)
  if arguments.contains("--json") {
    try? respond([
      "ok": false, "error": ["code": code, "message": message, "retryable": retryable],
      "warnings": [],
    ])
  } else {
    FileHandle.standardError.write(Data((message + "\n").utf8))
  }
  exit(code == "invalid_arguments" ? 2 : retryable ? 3 : 1)
}
