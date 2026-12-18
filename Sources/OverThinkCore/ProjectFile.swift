import Foundation

/// Confine each session to one editor or CLI invocation.
public final class ProjectFile {
  public enum Failure: Error, Equatable { case locked, conflict, lostLock, unsavedChanges }
  public let url: URL
  public private(set) var project: Project
  private var snapshot: Data
  private var original: Project?
  private var token: Data?
  private var lockURL: URL { url.appendingPathExtension("lock") }
  public var isEditing: Bool { original != nil }
  public var isLocked: Bool { FileManager.default.fileExists(atPath: lockURL.path) }

  public init(_ url: URL) throws {
    self.url = url.resolvingSymlinksInPath().standardizedFileURL
    snapshot = try Data(contentsOf: self.url)
    project = try Project(data: snapshot)
  }

  deinit { release() }

  private func release() {
    guard let token else { return }
    if (try? Data(contentsOf: lockURL)) == token {
      try? FileManager.default.removeItem(at: lockURL)
    }
    self.token = nil
  }

  private func verify() throws {
    guard let token, (try? Data(contentsOf: lockURL)) == token else { throw Failure.lostLock }
    guard (try? Data(contentsOf: url)) == snapshot else { throw Failure.conflict }
  }

  public func update(_ change: (Project) throws -> Project) throws {
    if let key = project.unknownField { throw ProjectError("Read-only: unknown field \(key)") }
    let next = try change(project)
    if let key = next.unknownField { throw ProjectError("Read-only: unknown field \(key)") }
    if !isEditing {
      let owner = Data("\(ProcessInfo.processInfo.processIdentifier) \(UUID())\n".utf8)
      do { try owner.write(to: lockURL, options: .withoutOverwriting) } catch CocoaError
        .fileWriteFileExists
      { throw Failure.locked }
      token = owner
      do { try verify() } catch {
        release()
        throw error
      }
      original = project
    } else {
      try verify()
    }
    project = next
  }

  package var history: History { History(url, project: project) }
  package func withWriter<T>(_ body: () throws -> T) throws -> T {
    let owned = isEditing
    try update { $0 }
    defer { if !owned { cancel() } }
    try history.adoptRename()
    return try body()
  }
  public func save(
    source: String = "gui", summary: String = "Edit", historyEnabled: Bool = true,
    accepting: UUID? = nil
  )
    throws
  {
    guard isEditing else { return }
    let data = try project.encoded()
    try verify()
    func replace() throws {
      try verify()
      try data.write(to: url, options: .atomic)
    }
    if historyEnabled, let original {
      try history.adoptRename()
      try history.record(
        original, project, source: source, summary: summary, accepting: accepting, commit: replace)
    } else {
      try replace()
    }
    snapshot = data
    original = nil
    release()
  }

  public func saveCopy(to destination: URL) throws {
    try project.encoded().write(to: destination, options: .withoutOverwriting)
  }

  public func cancel() {
    if let original { project = original }
    original = nil
    release()
  }

  @discardableResult public func reload() throws -> Bool {
    guard !isEditing else { throw Failure.unsavedChanges }
    let data = try Data(contentsOf: url)
    guard data != snapshot else { return false }
    project = try Project(data: data)
    snapshot = data
    return true
  }
}

extension ProjectFile {
  /// Only local writers whose PID is known to have exited can be reclaimed.
  public var abandonedOwner: String? {
    guard !isEditing, let raw = try? String(contentsOf: lockURL, encoding: .utf8) else {
      return nil
    }
    let parts = raw.split(whereSeparator: \.isWhitespace)
    guard parts.count == 2, let pid = Int32(parts[0]), pid > 0,
      UUID(uuidString: String(parts[1])) != nil,
      kill(pid, 0) == -1, errno == ESRCH
    else { return nil }
    return raw
  }

  public func releaseAbandonedLock(confirmedOwner: String) throws {
    guard abandonedOwner == confirmedOwner else { throw Failure.locked }
    try FileManager.default.removeItem(at: lockURL)
  }
}

/// One private recovery file per editing session. Never overwrite the source during recovery.
public struct RecoveryDraft {
  public let url: URL
  public init(directory: URL, project: Project) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    url = directory.appending(path: "Draft-\(UUID()).ot")
    try project.encoded().write(to: url, options: .withoutOverwriting)
  }
  public func checkpoint(_ project: Project) throws {
    try project.encoded().write(to: url, options: .atomic)
  }
  public func discard() throws { try FileManager.default.removeItem(at: url) }
  public static func read(_ url: URL) throws -> Project {
    try Project(data: Data(contentsOf: url))
  }
}
