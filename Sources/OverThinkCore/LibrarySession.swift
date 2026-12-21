import Foundation

package struct LibrarySession: Codable, Identifiable, Equatable {
  package let id: UUID
  package var name: String
  package var worktree: String?
  package var gitDirectory: String?
  package var commonDirectory: String?
  package var workspace: String?
  package var chat: UUID?
  package var archived: String?
  package var mode = "Proposals"
  package static var root: URL {
    let home =
      ProcessInfo.processInfo.environment["OVERTHINK_HOME"].map { URL(fileURLWithPath: $0) }
      ?? URL.homeDirectory.appending(path: ".overthink")
    return home.appending(path: "sessions").standardizedFileURL.resolvingSymlinksInPath()
  }
  package var directory: URL { Self.root.appending(path: id.uuidString) }
  package var url: URL { directory.appending(path: "project.ot") }
  package var metadata: URL { directory.appending(path: "session.json") }
  package var inbox: URL { directory.appending(path: "proposals") }
  package var feedback: URL { directory.appending(path: "feedback.json") }
  package static func load(_ id: UUID) throws -> Self {
    let folder = root.appending(path: id.uuidString)
    let value = try JSONDecoder().decode(
      Self.self, from: Data(contentsOf: folder.appending(path: "session.json")))
    guard value.id == id, folder.resolvingSymlinksInPath().path == folder.path else {
      throw ProjectError("Invalid session")
    }
    return value
  }
  package static func list() throws -> [Self] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: root.path) else { return [] }
    return try fm.contentsOfDirectory(atPath: root.path).compactMap { name -> Self? in
      guard let id = UUID(uuidString: name),
        fm.fileExists(atPath: root.appending(path: name + "/session.json").path)
      else { return nil }
      return try load(id)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  package static func at(_ url: URL?) -> Self? {
    guard let url, let id = UUID(uuidString: url.deletingLastPathComponent().lastPathComponent),
      let item = try? load(id), item.url.path == url.path
    else { return nil }
    return item
  }
  package static func create(
    name: String? = nil, project: Project? = nil, worktree: String? = nil, chat: UUID? = nil,
    workspace: String? = nil
  ) throws -> Self {
    let existing = try list().map { $0.name.lowercased() }
    var words = [String]()
    for a in [
      "red", "blue", "silent", "quiet", "happy", "green", "amber", "silver", "swift", "tiny",
      "golden", "bright",
    ] {
      for b in [
        "polar", "forest", "river", "snow", "sun", "moon", "lake", "sea", "rain", "mountain",
      ] {
        for c in ["bear", "fox", "whale", "wolf", "owl", "hare", "eagle", "deer", "tiger", "panda"]
        { words.append("\(a)-\(b)-\(c)") }
      }
    }
    let id = UUID()
    let generated =
      words.shuffled().first { !existing.contains($0) } ?? "red-polar-bear-" + id.uuidString
    var item = Self(id: id, name: name ?? generated, workspace: workspace, chat: chat)
    if let worktree { try item.bind(worktree) }
    let value = try project ?? Project.empty(named: item.name).addingDiagram("Domain", kind: .class)
    let fm = FileManager.default
    try fm.createDirectory(
      at: item.inbox, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    do {
      try value.encoded().write(to: item.url, options: .withoutOverwriting)
      try item.save()
    } catch {
      try? fm.removeItem(at: item.directory)
      throw error
    }
    return item
  }
  package mutating func save() throws {
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty,
      try !Self.list().contains(where: {
        $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame
      })
    else { throw ProjectError("Invalid or duplicate session name") }
    try JSONEncoder().encode(self).write(to: metadata, options: .atomic)
  }
  private static func git(_ path: String, _ args: [String]) throws -> String {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    p.arguments = ["-C", path] + args
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw ProjectError("Cannot verify Git worktree") }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
  }
  package mutating func bind(_ path: String?) throws {
    guard let path else {
      worktree = nil
      gitDirectory = nil
      commonDirectory = nil
      workspace = nil
      chat = nil
      return
    }
    let result = try Self.git(
      path,
      ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir"]
    ).components(separatedBy: "\n")
    guard result.count == 3 else { throw ProjectError("Invalid worktree") }
    if worktree != nil && gitDirectory != result[1] {
      workspace = nil
      chat = nil
    }
    worktree = result[0]
    gitDirectory = result[1]
    commonDirectory = result[2]
  }
  package var removed: Bool {
    guard let worktree, let gitDirectory, let commonDirectory, gitDirectory != commonDirectory,
      !FileManager.default.fileExists(atPath: gitDirectory),
      !FileManager.default.fileExists(atPath: worktree),
      let registered = try? Self.git(commonDirectory, ["worktree", "list", "--porcelain", "-z"])
    else { return false }
    return !registered.components(separatedBy: "\0").contains("worktree " + worktree)
  }
  package func projectFile() throws -> ProjectFile {
    let file = try ProjectFile(url)
    guard file.url.path == url.path else { throw ProjectError("Invalid session path") }
    return file
  }
  package func publish(_ review: ReviewRecord) throws {
    guard archived == nil, mode != "Read only" else { throw ProjectError("read_only") }
    try JSONEncoder().encode(review).write(
      to: inbox.appending(path: review.id.uuidString + ".json"), options: .atomic)
  }
  package func records() throws -> [ReviewRecord] {
    try FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil).filter {
      $0.pathExtension == "json"
    }.map { try JSONDecoder().decode(ReviewRecord.self, from: Data(contentsOf: $0)) }.sorted {
      $0.date > $1.date
    }
  }
  package func history() throws -> Feedback {
    guard FileManager.default.fileExists(atPath: feedback.path) else { return Feedback() }
    return try JSONDecoder().decode(Feedback.self, from: Data(contentsOf: feedback))
  }
}

package struct ReviewRecord: Codable, Identifiable {
  package struct Question: Codable, Identifiable {
    package let id: UUID
    package let title: String
    package let detail: String?
    package let target: UUID?
    package let diagram: UUID?
    package let options: [String]
    package let alternatives: [Data?]
    package init(
      title: String, detail: String?, target: UUID?, diagram: UUID?, options: [String],
      alternatives: [Data?]
    ) {
      id = UUID()
      self.title = title
      self.detail = detail
      self.target = target
      self.diagram = diagram
      self.options = options
      self.alternatives = alternatives
    }
  }
  package var id = UUID()
  package var date = Date()
  package let summary: String
  package let base: Data
  package let candidate: Data?
  package let questions: [Question]
  package let replyTo: UUID?
  package init(
    summary: String, base: Project, candidate: Project?, questions: [Question] = [],
    replyTo: UUID? = nil
  ) throws {
    self.summary = summary
    self.base = try base.encoded()
    self.candidate = try candidate?.encoded()
    self.questions = questions
    self.replyTo = replyTo
  }
}
package struct Feedback: Codable {
  package struct Message: Codable, Identifiable {
    package var id = UUID()
    package let review: UUID?
    package let decision: String?
    package let text: String
    package let chat: UUID?
    package var target: UUID?
    package var questions: [UUID]?
    package var diagram: UUID?
    package var revision: String?
    package var sent = false
    package var uncertain = false
    package init(review: UUID?, decision: String?, text: String, chat: UUID?) {
      self.review = review
      self.decision = decision
      self.text = text
      self.chat = chat
    }
  }
  package var messages = [Message]()
  package init() {}
  package func save(_ item: LibrarySession) throws {
    try JSONEncoder().encode(self).write(to: item.feedback, options: .atomic)
  }
}
