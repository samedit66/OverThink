import Foundation

package struct HistoryEntry: Codable, Identifiable {
  package let id: UUID
  package let parent: UUID?
  package let date: Date
  package let source, summary, snapshot: String
  package let checkpoint: Bool
  package let diagrams: [UUID]
}

package struct Proposal: Codable, Identifiable {
  package let id: UUID
  package let date: Date
  package let summary, base, candidate: String
  package let warnings: [String]
}

package struct History {
  package let folder: URL
  private let file: URL
  private var manifest: URL { folder.appending(path: "manifest.json") }
  private var snapshots: URL { folder.appending(path: "snapshots") }
  private let fm = FileManager.default
  private struct Index: Codable {
    var entries: [HistoryEntry] = []
    var proposals: [Proposal] = []
  }
  package init(_ url: URL, project: Project) {
    file = url
    let key =
      project.document.id.uuidString + "-" + digest(Data(url.lastPathComponent.utf8)).prefix(16)
    folder = url.deletingLastPathComponent().appending(path: ".history").appending(
      path: String(key))
  }
  private func check() throws {
    for url in [folder.deletingLastPathComponent(), folder, snapshots, manifest] {
      if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
        throw ProjectError("Unsafe history symlink")
      }
    }
  }
  private func read() throws -> Index {
    try check()
    guard fm.fileExists(atPath: manifest.path) else { return Index() }
    return try JSONDecoder().decode(Index.self, from: Data(contentsOf: manifest))
  }
  private func write(_ value: Index) throws {
    try check()
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(value).write(to: manifest, options: .atomic)
  }
  package var entries: [HistoryEntry] { get throws { try read().entries } }
  package var proposals: [Proposal] { get throws { try read().proposals } }
  private func store(_ project: Project) throws -> String {
    try check()
    let data = try project.encoded()
    let hash = digest(data)
    try fm.createDirectory(at: snapshots, withIntermediateDirectories: true)
    let target = snapshots.appending(path: hash + ".ot")
    if !fm.fileExists(atPath: target.path) { try data.write(to: target, options: .atomic) }
    guard try Data(contentsOf: target) == data else { throw ProjectError("Corrupt snapshot") }
    return hash
  }
  package func load(_ hash: String) throws -> Project {
    try check()
    guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else {
      throw ProjectError("Invalid snapshot")
    }
    let data = try Data(contentsOf: snapshots.appending(path: hash + ".ot"))
    guard digest(data) == hash else { throw ProjectError("Corrupt snapshot") }
    return try Project(data: data)
  }
  package func entry(_ id: String) throws -> HistoryEntry {
    guard let item = try entries.last(where: { $0.id == UUID(uuidString: id) || $0.snapshot == id })
    else { throw ProjectError("Unknown revision") }
    return item
  }
  package func version(_ id: String) throws -> Project { try load(entry(id).snapshot) }
  package func reverting(_ id: String, in current: Project) throws -> Project {
    let item = try entry(id)
    guard let parent = item.parent else { throw ProjectError("No previous version") }
    return try current.merging(from: load(item.snapshot), to: version(parent.uuidString))
  }
  // Writer owns the project lock. Stage both snapshots before replacing the document.
  package func record(
    _ base: Project, _ next: Project, source: String, summary: String,
    checkpoint: Bool = false, commit: () throws -> Void = {}
  ) throws {
    var index = try read()
    let previous = index
    func append(_ project: Project, _ label: String, _ origin: String, _ pinned: Bool) throws {
      let hash = try store(project)
      if !pinned && index.entries.last?.snapshot == hash { return }
      let parent = index.entries.last
      let changes = try parent.map { try load($0.snapshot).changes(to: project) } ?? []
      let affected = try project.diagrams.filter { d in
        let text = String(decoding: try JSONEncoder().encode(d), as: UTF8.self)
        return parent == nil
          || changes.contains { c in
            c.path.split(separator: "/").contains {
              UUID(uuidString: String($0)) != nil && text.contains($0)
            }
          }
      }.map(\.id)
      index.entries.append(
        HistoryEntry(
          id: UUID(), parent: parent?.id, date: Date(), source: origin, summary: label,
          snapshot: hash, checkpoint: pinned, diagrams: affected))
    }
    try append(base, "Initial state", "disk", false)
    try append(next, summary, source, checkpoint)
    try write(index)
    do { try commit() } catch {
      try write(previous)
      throw error
    }
  }
  package func propose(_ base: Project, _ next: Project, summary: String, warnings: [String]) throws
    -> Proposal
  {
    var index = try read()
    let value = try Proposal(
      id: UUID(), date: Date(), summary: summary, base: store(base), candidate: store(next),
      warnings: warnings)
    index.proposals.append(value)
    try write(index)
    return value
  }
  package func dismiss(_ id: UUID) throws {
    var index = try read()
    guard index.proposals.contains(where: { $0.id == id }) else {
      throw ProjectError("Unknown proposal")
    }
    index.proposals.removeAll { $0.id == id }
    try write(index)
  }
  package func prune(keeping count: Int) throws {
    guard count > 0 else { throw ProjectError("Expected positive count") }
    var index = try read()
    let keep = Set(index.entries.suffix(count).map(\.id))
    index.entries.removeAll { !$0.checkpoint && !keep.contains($0.id) }
    try write(index)
    let used = Set(
      index.entries.map(\.snapshot) + index.proposals.flatMap { [$0.base, $0.candidate] })
    for url in try fm.contentsOfDirectory(at: snapshots, includingPropertiesForKeys: nil) {
      let key = url.deletingPathExtension().lastPathComponent
      if url.pathExtension == "ot", key.count == 64, key.allSatisfy({ $0.isHexDigit }),
        !used.contains(key),
        let bytes = try? Data(contentsOf: url), digest(bytes) == key
      {
        try fm.removeItem(at: url)
      }
    }
  }
}
