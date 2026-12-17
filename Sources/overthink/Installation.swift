import Foundation
import OverThinkCore

struct Installation {
  let files = FileManager.default
  let executable = Bundle.main.executableURL!.resolvingSymlinksInPath()
  let environment = ProcessInfo.processInfo.environment

  var app: URL {
    executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  }

  var skill: URL {
    if app.pathExtension == "app" {
      return app.appendingPathComponent("Contents/Resources/skills/overthink")
    }
    let directory = executable.deletingLastPathComponent()
    let portable = directory.appendingPathComponent("skills/overthink")
    if files.fileExists(atPath: portable.path) { return portable }
    var parent = directory
    while parent.path != "/" && parent.lastPathComponent != ".build" {
      parent.deleteLastPathComponent()
    }
    guard parent.lastPathComponent == ".build" else { return portable }
    return parent.deletingLastPathComponent().appendingPathComponent("skills/overthink")
  }

  var link: String {
    get throws {
      guard let home = environment["HOME"], home.hasPrefix("/"), home != "/" else {
        throw ProjectError("Invalid HOME")
      }
      return home + "/.agents/skills/overthink"
    }
  }

  func version() throws -> String {
    guard let url = Bundle.module.url(forResource: "VERSION", withExtension: nil) else {
      throw ProjectError("VERSION resource missing")
    }
    return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(
      in: .whitespacesAndNewlines)
  }

  func checkSkill() throws {
    guard files.isReadableFile(atPath: skill.appendingPathComponent("SKILL.md").path) else {
      throw ProjectError("Missing skill at \(skill.path)")
    }
  }

  func manage(_ action: String) throws {
    guard ["path", "install", "uninstall"].contains(action) else { throw ProjectError(usage) }
    if action == "path" {
      try checkSkill()
      print(skill.path)
      return
    }
    let path = try link
    let target = try? files.destinationOfSymbolicLink(atPath: path)
    if target != nil || files.fileExists(atPath: path) {
      guard target == skill.path else { throw ProjectError("Existing skill preserved: \(path)") }
    }
    if action == "install" {
      try checkSkill()
      if target == nil {
        try files.createDirectory(
          at: URL(fileURLWithPath: path).deletingLastPathComponent(),
          withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: path, withDestinationPath: skill.path)
      }
    } else if target != nil && unlink(path) != 0 {
      throw ProjectError("Cannot unlink \(path)")
    }
    print(path)
  }

  func doctor() throws {
    let version = try version()
    print("OverThink \(version)")
    let command = (environment["PATH"] ?? "").split(separator: ":")
      .map { URL(fileURLWithPath: String($0)).appendingPathComponent("overthink") }
      .first { files.isExecutableFile(atPath: $0.path) }
    let path = try link
    let checks = [
      (
        "Application",
        files.isExecutableFile(
          atPath: app.appendingPathComponent("Contents/MacOS/OverThinkMac").path)
      ),
      (
        "Application version",
        Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
          == version
      ),
      ("CLI in PATH", command?.resolvingSymlinksInPath().path == executable.path),
      ("JSON schema", Bundle.module.url(forResource: "ot.schema", withExtension: "json") != nil),
      ("Bundled skill", (try? checkSkill()) != nil),
      ("Skill link: \(path)", (try? files.destinationOfSymbolicLink(atPath: path)) == skill.path),
    ]
    for (name, ok) in checks { print(ok ? "✓" : "✗", name) }
    if checks.contains(where: { !$0.1 }) { throw ProjectError("Incomplete installation") }
  }
}
