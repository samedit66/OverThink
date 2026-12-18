import Foundation
import Testing

@testable import OverThinkCore

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent()

private func withFile(_ name: String = "Login", _ test: (URL) throws -> Void) throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: folder) }
  let url = folder.appending(path: "test.ot")
  try FileManager.default.copyItem(
    at: root.appending(path: name == "Login" ? "Tests/Fixtures/Login.ot" : "Examples/\(name).ot"),
    to: url)
  try test(url)
}

@Test func canonicalSaveIsStable() throws {
  try withFile("Domain") { url in
    let bytes = try Data(contentsOf: url)
    let file = try ProjectFile(url)
    #expect(try Data(contentsOf: url) == bytes)
    try file.update { try $0.laidOut("Domain") }
    try file.save()
    let saved = try Data(contentsOf: url)
    #expect(String(decoding: saved, as: UTF8.self).hasPrefix("{\n  \"version\" : 4,"))
    let reopened = try Project(data: saved)
    #expect(try reopened.encoded() == saved)
    #expect(try reopened.select("Storage").nodes[1].y == 160)
    #expect(try reopened.select("Domain").nodes.allSatisfy { $0.x != nil })
  }
}

@Test func nestedUnknownFieldProtectsOriginal() throws {
  try withFile { url in
    let data = Data(
      try String(contentsOf: url, encoding: .utf8).replacingOccurrences(
        of: "\"line\" : 12", with: "\"line\" : 12, \"extra\" : 42"
      ).utf8)
    try data.write(to: url)
    let file = try ProjectFile(url)
    #expect(file.project.unknownField == "$.model.classes[0].source.extra")
    #expect(throws: ProjectError.self) { try file.update { $0 } }
    #expect(!file.isLocked)
    #expect(try Data(contentsOf: url) == data)
  }
}

@Test func conflictRetainsDraftAndCopy() throws {
  try withFile { url in
    let editor = try ProjectFile(url)
    let stale = try ProjectFile(url)
    try editor.update { try $0.renamed($0.document.id, to: "Draft") }
    let external = try stale.project.renamed(stale.project.document.id, to: "External").encoded()
    try external.write(to: url, options: .atomic)
    #expect(throws: ProjectFile.Failure.conflict) { try editor.save() }
    #expect(editor.isLocked && editor.isEditing)
    #expect(throws: ProjectFile.Failure.unsavedChanges) { try editor.reload() }
    let copy = url.appendingPathExtension("copy")
    try editor.saveCopy(to: copy)
    #expect(try ProjectFile(copy).project.name == "Draft")
    editor.cancel()
    #expect(throws: ProjectFile.Failure.conflict) { try stale.update { $0 } }
    #expect(!stale.isLocked)
    #expect(try editor.reload())
    #expect(editor.project.name == "External")
  }
}

@Test func ownershipCannotBeStolen() throws {
  try withFile { url in
    let editor = try ProjectFile(url)
    try editor.update { $0 }
    let lock = url.appendingPathExtension("lock")
    let replacement = Data("another owner".utf8)
    try replacement.write(to: lock, options: .atomic)
    #expect(throws: ProjectFile.Failure.lostLock) { try editor.save() }
    editor.cancel()
    #expect(try Data(contentsOf: lock) == replacement)
    #expect(throws: ProjectFile.Failure.locked) { try editor.update { $0 } }
  }
}

@Test func twoProcessesRespectWriter() throws {
  try withFile { url in
    let editor = try ProjectFile(url)
    func run(_ command: String) throws -> Int32 {
      let child = Process()
      #if DEBUG
        child.executableURL = root.appending(path: ".build/debug/overthink")
      #else
        child.executableURL = root.appending(path: ".build/release/overthink")
      #endif
      child.arguments =
        [command, url.path, "--json"] + (command == "layout" ? ["--diagram", "Auth"] : [])
      child.standardOutput = FileHandle.nullDevice
      try child.run()
      child.waitUntilExit()
      return child.terminationStatus
    }
    try editor.update { try $0.renamed($0.document.id, to: "Changed") }
    #expect(try run("validate") == 0)
    #expect(try run("layout") == 1)
    #expect(try ProjectFile(url).project.name == "Login")
    try editor.save()
    #expect(try run("layout") == 0)
    #expect(try editor.reload())
    #expect(editor.project.name == "Changed")
    #expect(try editor.project.select("Auth").nodes[0].x == 20)
    #expect(try editor.project.select("Sign in").relationCount == 3)
  }
}

@Test func sequenceReferencesAndStyles() throws {
  try withFile { url in
    let source = try String(contentsOf: url, encoding: .utf8)
    for (before, after) in [
      ("\"operationId\" : \"3D6C37F9", "\"operationId\" : \"C2765D92"),
      ("\"style\" : \"service\"", "\"style\" : \"missing\""),
      ("\"classId\" : \"C68DAAB7", "\"classId\" : \"FFFFFFFF"),
      ("\"kind\" : \"loop\"", "\"kind\" : \"self\""),
    ] {
      #expect(throws: ProjectError.self) {
        try Project(data: Data(source.replacingOccurrences(of: before, with: after).utf8))
      }
    }
    let project = try ProjectFile(url).project
    let id = try #require(project.document.model.classes.first?.members?.last?.id)
    let renamed = try project.renamed(id, to: "signIn")
    #expect(try renamed.select("Sign in").sequence?.events.first?.operationId == id)
    #expect(try Project(data: renamed.encoded()).encoded() == renamed.encoded())
  }
}

@Test func failedReloadAndRejectedEditLeaveStateIntact() throws {
  try withFile { url in
    let editor = try ProjectFile(url)
    #expect(throws: ProjectError.self) {
      try editor.update { try $0.renamed($0.document.id, to: " ") }
    }
    #expect(!editor.isLocked)
    try Data("{".utf8).write(to: url)
    #expect(throws: DecodingError.self) { try editor.reload() }
    #expect(editor.project.name == "Login")
    #expect(throws: ProjectFile.Failure.conflict) { try editor.update { $0 } }
    #expect(!editor.isLocked)
  }
}

@Test func deletingClassifierDetachesLinkedReferences() throws {
  try withFile { url in
    let original = try ProjectFile(url).project
    let auth = try original.select("Auth")
    let owner = auth.nodes[0].elementId
    let method = try #require(original.members(of: owner).last?.id)
    let hidden = try original.toggleMember(method, of: owner, in: auth.id)
    let changed = try hidden.removingClass(owner)
    let seq = try #require(changed.select("Sign in").sequence)
    #expect(seq.participants.last?.name == "LoginService")
    #expect(seq.events.first?.text == "login()")
    #expect(seq.events.first?.operationId == nil)
    #expect(changed.relations.isEmpty)
    #expect(original.classes[owner] != nil)
    let detached = try original.removingClass(auth.nodes[1].elementId)
    #expect(detached.classes[owner]?.members?.first?.type?.text == "User")
  }
}
