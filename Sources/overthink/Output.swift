import Foundation
import OverThinkCore

struct Output {
  var warnings: [String] = []
  var output: String?
}
func exportOutput(_ command: String, _ project: Project, _ options: [String: String]) throws
  -> Output
{
  var response = Output()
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

  return response
}
func openProject(_ file: ProjectFile) throws {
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

}
