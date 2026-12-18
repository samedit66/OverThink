import CryptoKit
import Foundation

package struct Package: Codable, Sendable {
  package let id: UUID
  package var name: String
  package var parentId: UUID?
  package var details: String?
}

// Stable identities make independent migrations and automatic layout reproducible.
private func derivedID(_ seed: String) -> UUID {
  let bytes = SHA256.hash(data: Data(seed.utf8))
  return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
}

private func checkTree(_ ids: Set<UUID>, _ parents: [UUID: UUID]) throws {
  var checked = Set<UUID>()
  for id in ids {
    var path = Set<UUID>()
    var next: UUID? = id
    while let child = next, !checked.contains(child) {
      guard ids.contains(child), path.insert(child).inserted else {
        throw ProjectError("Missing or cyclic parent for \(id)")
      }
      next = parents[child]
    }
    checked.formUnion(path)
  }
}

extension Model {
  func packagePath(_ id: UUID?) -> String? {
    var parts = [String]()
    var next = id
    while let key = next, let p = packages?.first(where: { $0.id == key }),
      parts.count < (packages?.count ?? 0)
    {
      parts.append(p.name)
      next = p.parentId
    }
    return parts.isEmpty ? nil : parts.reversed().joined(separator: ".")
  }

  mutating func migratePackages() {
    for i in classes.indices where classes[i].packageId == nil && classes[i].enclosingClassId == nil
    {
      guard let path = classes[i].package,
        !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { continue }
      let parts = path.components(separatedBy: ".")
      var parent: UUID?
      for part in parts.contains(where: {
        $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }) ? [path] : parts {
        if let p = packages?.first(where: { $0.parentId == parent && $0.name == part }) {
          parent = p.id
        } else {
          let seed = "package/\(parent?.uuidString ?? "")/\(part)"
          var id = derivedID(seed)
          while packages?.contains(where: { $0.id == id }) == true {
            id = derivedID(seed + id.uuidString)
          }
          if packages == nil { packages = [] }
          packages?.append(Package(id: id, name: part, parentId: parent))
          parent = id
        }
      }
      classes[i].packageId = parent
    }
  }

  func validateHierarchy() throws {
    let list = packages ?? []
    var parents = [UUID: UUID]()
    var siblings = [UUID?: Set<String>]()
    for p in list {
      guard siblings[p.parentId, default: []].insert(p.name).inserted else {
        throw ProjectError("Duplicate package: \(p.name)")
      }
      parents[p.id] = p.parentId
    }
    let ids = Set(list.map(\.id))
    try checkTree(ids, parents)
    parents.removeAll()
    for c in classes {
      if c.enclosingClassId != nil && c.package != nil {
        throw ProjectError("Nested class inherits its package")
      }
      if let p = c.packageId,
        !ids.contains(p) || c.enclosingClassId != nil
          || (c.package != nil && c.package != packagePath(p))
      {
        throw ProjectError("Invalid package for \(c.name)")
      }
      parents[c.id] = c.enclosingClassId
    }
    try checkTree(Set(classes.map(\.id)), parents)
  }

  func packageOf(_ item: Classifier) -> UUID? {
    var owner = item
    while let id = owner.enclosingClassId, let value = classes.first(where: { $0.id == id }) {
      owner = value
    }
    return owner.packageId
  }

  mutating func assign(_ box: Container?, to i: Int) {
    guard classes[i].enclosingClassId == nil else { return }
    classes[i].packageId = box?.packageId
    classes[i].package = packagePath(box?.packageId) ?? box?.name
  }
}

extension Diagram {
  func validateContainers(_ model: Model) throws {
    if nesting != nil && type != .class { throw ProjectError("Nesting requires a class diagram") }
    let boxes = containers ?? []
    var parents = [UUID: UUID]()
    var used = Set<UUID>()
    for box in boxes {
      if type != .class && (box.parentId != nil || box.packageId != nil || box.collapsed != nil) {
        throw ProjectError("Hierarchy requires class diagram")
      }
      if let id = box.packageId {
        guard let p = model.packages?.first(where: { $0.id == id }), used.insert(id).inserted else {
          throw ProjectError("Invalid package view")
        }
        if let parent = boxes.first(where: { $0.id == box.parentId })?.packageId,
          parent != p.parentId
        {
          throw ProjectError("Inconsistent package parent")
        }
      }
      parents[box.id] = box.parentId
    }
    try checkTree(Set(boxes.map(\.id)), parents)
  }

  var orderedContainers: [Container] {
    let list = containers ?? []
    if !list.contains(where: { $0.parentId != nil }) { return list }
    let children = Dictionary(grouping: list, by: \.parentId)
    var result = children[nil] ?? []
    var index = 0
    while index < result.count {
      let id = result[index].id
      result += children[id] ?? []
      index += 1
    }
    return result
  }

  func descendants(of id: UUID) -> Set<UUID> {
    var ids: Set<UUID> = [id]
    for box in orderedContainers where ids.contains(box.parentId ?? box.id) { ids.insert(box.id) }
    return ids
  }
}

extension Project {
  func classTitle(_ c: Classifier, in diagram: Diagram, grouped: Bool) -> String {
    var names = [c.name]
    var owner = c
    while let id = owner.enclosingClassId, let value = classes[id] {
      if diagram.nesting != nil && diagram.nesting != .qualified
        && diagram.nodes.contains(where: { $0.elementId == id })
      {
        break
      }
      names.append(value.name)
      owner = value
    }
    if !grouped, let path = document.model.packagePath(owner.packageId) ?? owner.package {
      names.append(path)
    }
    return names.reversed().joined(separator: "::")
  }

  package func groupedByPackage(_ selector: String?) throws -> Project {
    let view = try select(selector)
    guard view.type == .class else { throw ProjectError("Expected class diagram") }
    return try modifying(view.id) { diagram, model in
      model.migratePackages()
      var boxes = diagram.containers ?? []
      for i in diagram.nodes.indices {
        guard let current = model.classes.first(where: { $0.id == diagram.nodes[i].elementId }),
          let leaf = model.packageOf(current)
        else { continue }
        if let id = diagram.nodes[i].container,
          boxes.first(where: { $0.id == id })?.packageId == nil
        {
          continue
        }
        var next: UUID? = leaf
        var chain = [Package]()
        while let id = next, let p = model.packages?.first(where: { $0.id == id }) {
          chain.append(p)
          next = p.parentId
        }
        var parent: UUID?
        for p in chain.reversed() {
          if let box = boxes.first(where: { $0.packageId == p.id }) {
            parent = box.id
            continue
          }
          var box = Container(
            id: derivedID("\(view.id)/\(p.id)"), name: p.name, x: 0, y: 0, width: 160, height: 80)
          box.parentId = parent
          box.packageId = p.id
          boxes.append(box)
          parent = box.id
        }
        diagram.nodes[i].container = parent
      }
      diagram.containers = boxes
    }
  }
}

extension Project {
  package func withNesting(_ mode: Diagram.Nesting, in selector: String?) throws -> Project {
    let diagram = try select(selector)
    guard diagram.type == .class else { throw ProjectError("Expected class diagram") }
    return try modifying(diagram.id) { view, _ in view.nesting = mode }
  }
}

extension Diagram {
  // Resolve hidden endpoints to their outermost visible representative.
  func projection(_ project: Project) -> [UUID: UUID] {
    var proxies = [UUID: UUID]()
    for group in orderedContainers {
      if let parent = group.parentId, let proxy = proxies[parent] {
        proxies[group.id] = proxy
      } else if group.collapsed == true {
        proxies[group.id] = group.id
      }
    }
    let ids = Set(nodes.map(\.elementId))
    for node in nodes {
      if let id = node.container, let proxy = proxies[id] {
        proxies[node.elementId] = proxy
      } else if nesting == .inline {
        var key = node.elementId
        while let parent = project.classes[key]?.enclosingClassId, ids.contains(parent) {
          key = parent
        }
        if key != node.elementId { proxies[node.elementId] = key }
      }
    }
    for node in nodes {
      if let id = proxies[node.elementId], let outer = proxies[id] {
        proxies[node.elementId] = outer
      }
    }
    return proxies
  }
}

extension Project {
  package func scoped(_ id: UUID, package path: String?, enclosing owner: UUID?) throws -> Project {
    var copy = document
    guard let i = copy.model.classes.firstIndex(where: { $0.id == id }), path == nil || owner == nil
    else {
      throw ProjectError("Expected a class and one scope")
    }
    copy.model.classes[i].enclosingClassId = owner
    copy.model.classes[i].package = path
    copy.reconcilePackage(of: id, from: document)
    return try Project(document: copy, unknownField: unknownField)
  }

  package func folding(_ id: UUID, collapsed: Bool) throws -> Project {
    for view in diagrams where view.type == .class {
      if var box = view.containers?.first(where: { $0.id == id }) {
        box.collapsed = collapsed
        return try framing(box, in: view.id)
      }
    }
    throw ProjectError("Unknown class container")
  }
}
