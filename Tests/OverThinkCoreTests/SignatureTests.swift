import Foundation
import Testing

@testable import OverThinkCore

@Test(arguments: [
  "+find(keys: Map<String, List<? extends User>>, ids: int[]): Optional<User>",
  "+find(keys: dict[str, list[User]], f: Callable[[str, int], bool]): User | None",
  "+fetch!(id: integer(), opts: %{String.t() => [User.t()]} = %{}): {:ok, User.t()} | :error",
  "run(f: (integer(), atom() -> :ok), x: result(t, e)): list(User.t()) {static}",
  #"search(q: str = "a, \"b\" = [)", mode: Literal['x', 'y'] = 'x,y'): bool"#,
  "save(data: Result<list[User], Error>, force = false) {abstract}",
])
func signatureRoundTrip(_ line: String) throws {
  let member = try Member.parse(line)
  #expect(member.parameters?.count == 2)
  #expect(try Project.empty().signature(member) == line)
}

@Test(arguments: [
  "- : String", "-name:", "-count: int =", "+find(: UUID)", "+find(id: UUID,)",
  "+find(id: UUID", "-users: List<User]", "-users: dict[str, list[User]",
  "-name: str = \"John", "a: [<x]>", "f(a: T))", "f() = 0", "x: T\ny: U",
])
func invalidSignature(_ line: String) {
  #expect(throws: ProjectError.self) { try Member.parse(line) }
}

@Test func signatureEditingAndExport() throws {
  var project = try Project.empty().addingDiagram("Demo", kind: .class)
  project = try project.adding("Service", kind: "class", in: project.diagrams[0].id)
  let id = try #require(project.diagrams[0].nodes.first?.elementId)
  let line = "+fetch(id: integer()): {:ok, User.t()} | :error"
  project = try project.addingMembers("-status: :active | :inactive = :active\n" + line, to: id)
  let old = try #require(project.classes[id]?.members?.last)
  let updated = line.replacingOccurrences(of: "id:", with: "key:")
  project = try project.replacingMembers(updated, of: id, operations: true)
  project = try Project(data: project.encoded())
  let member = try #require(project.classes[id]?.members?.last)
  #expect(member.id == old.id)
  #expect(member.parameters?.first?.id == old.parameters?.first?.id)
  #expect(member.type?.text == "{:ok, User.t()} | :error")
  #expect(project.classes[id]?.members?.first?.defaultValue == ":active")
  let diagram = project.diagrams[0]
  for format in ["puml", "mermaid"] {
    let output = try project.textExport(diagram, format: format)
    #expect(String(decoding: output.data, as: UTF8.self).contains(updated))
  }
  let svg = try Preview(project: project, diagram: diagram).render(format: "svg")
  #expect(String(decoding: svg, as: UTF8.self).contains(updated))
}

@Test func unchangedLegacySignatureSurvivesSectionEdit() throws {
  var project = try Project.empty().addingDiagram("Demo", kind: .class)
  project = try project.adding("Service", kind: "class", in: project.diagrams[0].id)
  let id = try #require(project.diagrams[0].nodes.first?.elementId)
  project = try project.addingMembers("items: List<User>\ncount: int", to: id)
  var document = project.document
  document.model.classes[0].members?[0].type?.text = "List<User]"
  project = try Project(document: document)
  let legacy = "items: List<User]"
  project = try project.replacingMembers(legacy + "\nsize: int", of: id, operations: false)
  #expect(project.members(of: id).map(\.signature) == [legacy, "size: int"])
  #expect(throws: ProjectError.self) {
    try project.replacingMembers(legacy + "\n" + legacy, of: id, operations: false)
  }
}

@Test func documentedSignaturesParse() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  let guide = try String(
    contentsOf: root.appendingPathComponent("docs/signatures.md"), encoding: .utf8)
  let examples = guide.components(separatedBy: "```text\n").dropFirst()
  #expect(!examples.isEmpty)
  let project = try Project.empty()
  for block in examples {
    for line in block.prefix(while: { $0 != "`" }).split(separator: "\n") {
      let member = try Member.parse(String(line))
      #expect(
        project.signature(member)
          == line.replacingOccurrences(of: #"^([+#~-]) "#, with: "$1", options: .regularExpression))
    }
  }
}
