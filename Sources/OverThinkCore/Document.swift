import Foundation

package struct Document: Codable {
  private struct Header: Decodable { let version: Int }
  static let currentVersion = 3
  package var version: Int
  package let id: UUID
  package var name: String
  package var model: Model
  package var diagrams: [Diagram]
  package var styles: [String: Style]?

  static func read(_ data: Data) throws -> (Document, String?) {
    let decoder = JSONDecoder()
    let version = try decoder.decode(Header.self, from: data).version
    guard (1...currentVersion).contains(version) else {
      throw ProjectError("Unsupported version \(version)")
    }
    var document = try decoder.decode(Document.self, from: data)
    if version == 1 {
      // The class-only v1 profile uses the same fields. New fields are optional.
      guard document.diagrams.allSatisfy({ $0.type == .class }) else {
        throw ProjectError("Sequence diagrams require version 2")
      }
      document.version = currentVersion
    }
    if version < 3 {
      guard document.model.subjects == nil, document.model.links == nil,
        document.diagrams.allSatisfy({
          $0.type != .useCase && $0.containers == nil && $0.nodes.allSatisfy { $0.container == nil }
        })
      else { throw ProjectError("Use cases and containers require version 3") }
      document.version = currentVersion
    }
    let input = try JSONSerialization.jsonObject(with: data)
    let known = try JSONSerialization.jsonObject(with: JSONEncoder().encode(document))
    return (document, unknownField(input, known, path: "$"))
  }

  // Compare the original key tree with the typed round trip, including nested arrays.
  private static func unknownField(_ input: Any, _ known: Any, path: String) -> String? {
    if let object = input as? [String: Any], let fields = known as? [String: Any] {
      for key in object.keys.sorted() {
        let child = path + "." + key
        guard let value = fields[key] else { return child }
        if let missing = unknownField(object[key] as Any, value, path: child) { return missing }
      }
    } else if let values = input as? [Any], let decoded = known as? [Any] {
      for (i, pair) in zip(values, decoded).enumerated() {
        if let missing = unknownField(pair.0, pair.1, path: "\(path)[\(i)]") { return missing }
      }
    }
    return nil
  }

  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    let json = String(decoding: try encoder.encode(self), as: UTF8.self)
    // Only top-level keys have exactly two spaces of indentation.
    var lines = json.components(separatedBy: "\n")
    guard let index = lines.firstIndex(where: { $0.hasPrefix("  \"version\"") }) else {
      throw ProjectError("Cannot encode version")
    }
    lines.remove(at: index)
    if lines[index - 1].hasSuffix(",") { lines[index - 1].removeLast() }
    lines.insert("  \"version\" : \(version),", at: 1)
    return Data((lines.joined(separator: "\n") + "\n").utf8)
  }
}
