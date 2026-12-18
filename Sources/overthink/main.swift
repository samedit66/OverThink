import Foundation
import OverThinkCore

let usage = """
  Usage: overthink --version
         overthink doctor
         overthink skill path|install|uninstall
         overthink schema
         overthink open FILE [--json]
         overthink export FILE [--diagram ID] --format puml|mermaid --output PATH [--json]
         overthink export FILE --all --format png|pdf|svg|puml|mermaid --output NEW_DIRECTORY [--json]
         overthink validate FILE [--json]
         overthink add-diagram FILE --kind class|sequence|useCase --name NAME
         overthink add FILE --diagram ID --kind KIND --name NAME [--x X --y Y]
         overthink connect FILE --diagram ID --kind KIND --from UUID --to UUID [--label TEXT]
         overthink rename FILE --id UUID --name NAME
         overthink scope FILE --id CLASS_UUID (--package PATH | --owner CLASS_UUID | --root)
         overthink fold FILE --id CONTAINER_UUID --state collapsed|expanded
         overthink inspect FILE [--json]
         overthink layout FILE [--diagram ID] [--mode hybrid|automatic|manual] [--packages] [--nesting qualified|linked|inline] [--selection UUID,UUID] [--json]
         overthink render FILE [--diagram ID] --output NEW.png|NEW.pdf|NEW.svg [--scale N] [--margin N] [--transparent] [--json]
  """

struct Summary: Encodable {
  let id: UUID
  let name: String
  let type: Diagram.Kind
  let nodes, relations: Int
  struct Element: Encodable {
    let id: UUID
    let name: String
  }
  let elements: [Element]
  let containers: [Element]?
}

struct Response: Encodable {
  var ok = true
  var error: String?
  var project: String?
  var diagrams: [Summary]?
  var output: String?
  var intersections: Int?
  var warnings: [String] = []
}

func run(_ args: [String]) throws -> Response {
  if args == ["schema"] {
    guard let url = Bundle.module.url(forResource: "ot.schema", withExtension: "json") else {
      throw ProjectError("Schema resource missing")
    }
    FileHandle.standardOutput.write(try Data(contentsOf: url))
    exit(0)
  }
  guard args.count >= 2 else { throw ProjectError(usage) }
  let command = args[0]
  let allowed: [String: Set<String>] = [
    "add-diagram": ["--kind", "--name"], "add": ["--diagram", "--kind", "--name", "--x", "--y"],
    "connect": ["--diagram", "--kind", "--from", "--to", "--label"], "rename": ["--id", "--name"],
    "scope": ["--id", "--package", "--owner", "--root"], "fold": ["--id", "--state"],
    "validate": [], "inspect": [], "open": [],
    "layout": ["--diagram", "--mode", "--selection", "--packages", "--nesting"],
    "export": ["--diagram", "--output", "--format", "--all", "--selection"],
    "render": ["--diagram", "--output", "--scale", "--margin", "--transparent"],
  ]
  guard let keys = allowed[command] else { throw ProjectError(usage) }
  var options: [String: String] = [:]
  var rest = args.dropFirst(2)
  while let key = rest.popFirst() {
    guard keys.contains(key), options[key] == nil else { throw ProjectError(usage) }
    if key == "--root" || key == "--packages" || key == "--transparent" || key == "--all" {
      options[key] = "true"
      continue
    }
    guard let value = rest.popFirst(), !value.hasPrefix("--") else { throw ProjectError(usage) }
    options[key] = value
  }
  let file = try ProjectFile(URL(fileURLWithPath: args[1]))
  let project = file.project
  var response = Response(project: project.name)
  if let path = project.unknownField {
    response.warnings.append("Read-only: unknown field " + path)
  }
  switch command {
  case "open":
    let executable = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
      .resolvingSymlinksInPath()
    let directory = executable.deletingLastPathComponent()
    let app = [
      directory,
      directory.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(),
    ]
    .map { $0.appending(path: "OverThink.app") }.first {
      FileManager.default.fileExists(atPath: $0.path)
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments =
      (app.map { ["-a", $0.path] } ?? ["-b", "local.overthink.editor"]) + [file.url.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw ProjectError("Run sh scripts/package.sh after a release build")
    }
  case "add-diagram", "add", "connect", "rename", "scope", "fold":
    func required(_ key: String) throws -> String {
      guard let value = options[key] else { throw ProjectError("Missing " + key) }
      return value
    }
    func uuid(_ key: String) throws -> UUID {
      guard let id = UUID(uuidString: try required(key)) else {
        throw ProjectError("Expected UUID")
      }
      return id
    }
    try file.update { current in
      if command == "scope" {
        guard options.count == 2,
          options["--package"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != true
        else { throw ProjectError(usage) }
        return try current.scoped(
          uuid("--id"), package: options["--package"],
          enclosing: options["--owner"] == nil ? nil : uuid("--owner"))
      }
      if command == "fold" {
        let state = try required("--state")
        guard ["collapsed", "expanded"].contains(state) else { throw ProjectError(usage) }
        return try current.folding(uuid("--id"), collapsed: state == "collapsed")
      }
      if command == "rename" { return try current.renamed(uuid("--id"), to: required("--name")) }
      let kind = try required("--kind")
      if command == "add-diagram" {
        guard let type = Diagram.Kind(rawValue: kind) else {
          throw ProjectError("Invalid diagram kind")
        }
        return try current.addingDiagram(required("--name"), kind: type)
      }
      let id = try current.select(required("--diagram")).id
      if command == "connect" {
        return try current.connecting(
          uuid("--from"), uuid("--to"), kind: kind, label: options["--label"] ?? "", in: id)
      }
      var point: CGPoint?
      if options["--x"] != nil || options["--y"] != nil {
        guard let x = Double(try required("--x")), let y = Double(try required("--y")), x.isFinite,
          y.isFinite
        else { throw ProjectError("Invalid position") }
        point = CGPoint(x: x, y: y)
      }
      return try current.adding(required("--name"), kind: kind, in: id, at: point)
    }
    try file.save()
  case "layout":
    guard let mode = Project.LayoutMode(rawValue: options["--mode"] ?? "hybrid") else {
      throw ProjectError(usage)
    }
    let selection = try options["--selection"].map { list in
      Set(
        try list.components(separatedBy: ",").map { value in
          guard let id = UUID(uuidString: value) else {
            throw ProjectError("Expected UUID in selection")
          }
          return id
        })
    }
    try file.update { original in
      var project = original
      if options["--packages"] != nil {
        guard mode == .automatic, selection == nil else {
          throw ProjectError("--packages requires full automatic layout")
        }
        project = try project.groupedByPackage(options["--diagram"])
      }
      if let value = options["--nesting"] {
        guard let nesting = Diagram.Nesting(rawValue: value) else {
          throw ProjectError("Invalid nesting")
        }
        project = try project.withNesting(nesting, in: options["--diagram"])
      }
      return try project.laidOut(options["--diagram"], mode: mode, selection: selection)
    }
    response.warnings += try Preview(
      project: file.project, diagram: file.project.select(options["--diagram"])
    ).warnings
    try file.save()
  case "render", "export":
    guard let path = options["--output"] else { throw ProjectError(usage) }
    let url = URL(fileURLWithPath: path)
    if options["--all"] != nil {
      guard let format = options["--format"], options["--diagram"] == nil,
        options["--selection"] == nil
      else { throw ProjectError(usage) }
      response.warnings += try project.exportAll(to: url, format: format)
      response.output = path
      return response
    }
    let diagram = try project.select(options["--diagram"])
    let data: Data
    if command == "render" {
      guard let margin = Double(options["--margin"] ?? "32"),
        let scale = Double(options["--scale"] ?? "2")
      else { throw ProjectError("Expected numeric margin and scale") }
      let preview = try Preview(project: project, diagram: diagram, margin: margin)
      data = try preview.render(
        format: url.pathExtension.lowercased(), transparent: options["--transparent"] != nil,
        scale: scale)
      response.warnings += preview.warnings
    } else {
      guard let format = options["--format"] else { throw ProjectError(usage) }
      let selection = try options["--selection"].map { value in
        guard let id = UUID(uuidString: value) else {
          throw ProjectError("Expected UUID in selection")
        }
        return id
      }
      let result = try project.export(diagram, format: format, selection: selection)
      data = result.data
      response.warnings += result.warnings
    }
    try data.write(to: url, options: .withoutOverwriting)
    response.output = path
  default:
    for diagram in project.diagrams {
      let preview = try Preview(project: project, diagram: diagram)
      response.warnings += preview.warnings
      response.intersections = (response.intersections ?? 0) + preview.intersections
    }
    if command == "inspect" {
      response.diagrams = project.diagrams.map {
        Summary(
          id: $0.id, name: $0.name, type: $0.type, nodes: $0.nodeCount, relations: $0.relationCount,
          elements: project.elements(in: $0).map { Summary.Element(id: $0.id, name: $0.name) },
          containers: $0.containers?.map { Summary.Element(id: $0.id, name: $0.name) })
      }
    }
  }
  return response
}
let arguments = CommandLine.arguments.dropFirst()
if arguments.elementsEqual(["--help"]) {
  print(usage)
  exit(0)
}
let response: Response
do {
  if arguments.elementsEqual(["--version"]) {
    print("OverThink \(try Installation().version())")
    exit(0)
  }
  if arguments.elementsEqual(["doctor"]) {
    try Installation().doctor()
    exit(0)
  }
  if arguments.first == "skill" {
    guard arguments.count == 2, let action = arguments.last
    else { throw ProjectError(usage) }
    try Installation().manage(action)
    exit(0)
  }
  response = try run(arguments.filter { $0 != "--json" })
} catch {
  response = Response(ok: false, error: String(describing: error))
}
if arguments.contains("--json") {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  print(String(decoding: try encoder.encode(response), as: UTF8.self))
} else if let error = response.error {
  FileHandle.standardError.write(Data((error + "\n").utf8))
} else {
  print("OK", response.output ?? response.project ?? "")
  for diagram in response.diagrams ?? [] {
    print(
      diagram.id, diagram.name, diagram.type.rawValue, diagram.nodes, "nodes,", diagram.relations,
      "relations")
  }
  for warning in response.warnings { print("Warning:", warning) }
}
exit(response.ok ? 0 : 1)
