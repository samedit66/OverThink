import CryptoKit
import Foundation

package typealias JSONObject = [String: Any]

package func digest(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

package func jsonData(_ value: Any) throws -> Data {
  try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
}

package func jsonObject(_ data: Data) throws -> JSONObject {
  guard let value = try JSONSerialization.jsonObject(with: data) as? JSONObject else {
    throw ProjectError("Expected object")
  }
  return value
}

package struct Change: Codable {
  package let path: String
  package let kind: String
  package let before, after: String?
  package var category: String {
    let key = path.split(separator: "/").last.map(String.init) ?? ""
    if ["x", "y", "width", "height", "points", "routing", "gap"].contains(key) {
      return "geometry"
    }
    if path.contains("/styles/") || path.contains("/overrides") || key == "style" { return "style" }
    if path.contains("/relations/") || path.contains("/links/") || path.contains("/routes/") {
      return "relation"
    }
    return "model"
  }
}

private func equal(_ a: Any?, _ b: Any?) -> Bool {
  guard let a, let b else { return a == nil && b == nil }
  return (a as? NSObject)?.isEqual(b) == true
}

private func keyed(_ items: [Any]) -> ([String], JSONObject)? {
  var ids = [String]()
  var index = JSONObject()
  for item in items {
    let obj = item as? JSONObject
    guard let id = (obj?["id"] ?? obj?["elementId"] ?? obj?["relationId"] ?? item) as? String,
      UUID(uuidString: id) != nil, index[id] == nil
    else { return nil }
    ids.append(id)
    index[id] = item
  }
  return (ids, index)
}

// Compare declarations by identity. Preserve ordering, including sequence events.
private func walk(
  _ old: Any?, _ proposed: Any?, _ current: Any?, _ path: String,
  _ changes: inout [Change]
) throws -> Any? {
  if equal(old, proposed) { return current }
  if let a = old as? JSONObject, let b = proposed as? JSONObject, var c = current as? JSONObject {
    for k in Set(a.keys).union(b.keys).sorted() {
      c[k] = try walk(a[k], b[k], c[k], path + "/" + k, &changes)
    }
    return c
  }
  if let a = old as? [Any], let b = proposed as? [Any], let c = current as? [Any],
    let (ai, am) = keyed(a), let (bi, bm) = keyed(b), let (ci, cm) = keyed(c)
  {
    guard let merged = try walk(am, bm, cm, path, &changes) as? JSONObject else {
      throw ProjectFile.Failure.conflict
    }
    var order = ci
    if ai != bi {
      if ci == ai || ci == bi {
        order = bi
      } else if ai.filter({ bm[$0] != nil }) == bi && ci.filter({ am[$0] != nil }) == ai {
        // Reverting an insertion should leave later independent additions intact.
        order = ci.filter { am[$0] == nil || bm[$0] != nil }
      } else if bi.starts(with: ai) && ci.starts(with: ai) {
        order += bi.dropFirst(ai.count).filter { !ci.contains($0) }
      } else {
        throw ProjectFile.Failure.conflict
      }
      if Set(ai) == Set(bi) {
        changes.append(
          Change(
            path: path + "/order", kind: "update", before: ai.joined(separator: ","),
            after: bi.joined(separator: ",")))
      }
    }
    return order.compactMap { merged[$0] }
  }
  guard equal(old, current) || equal(proposed, current) else { throw ProjectFile.Failure.conflict }
  func description(_ x: Any?) throws -> String? {
    try x.map { String(decoding: try jsonData($0), as: UTF8.self) }
  }
  changes.append(
    try Change(
      path: path, kind: old == nil ? "create" : proposed == nil ? "delete" : "update",
      before: description(old), after: description(proposed)))
  return proposed
}

extension Project {
  package var revisionHash: String { get throws { try digest(encoded()) } }
  package var object: JSONObject { get throws { try jsonObject(JSONEncoder().encode(document)) } }
  package func changes(to next: Project) throws -> [Change] {
    var changes = [Change]()
    let base = try object
    _ = try walk(base, next.object, base, "", &changes)
    return changes
  }
  package func merging(from base: Project, to proposed: Project) throws -> Project {
    guard document.id == base.document.id, document.id == proposed.document.id,
      unknownField == nil
    else { throw ProjectFile.Failure.conflict }
    var changes = [Change]()
    guard let merged = try walk(base.object, proposed.object, object, "", &changes) else {
      throw ProjectFile.Failure.conflict
    }
    return try Project(data: jsonData(merged))
  }
}
