import Foundation

package enum ArrowHead: String, Codable, CaseIterable, Sendable {
  case plain, open, filled, triangle, diamond, solidDiamond, circle, dot, cross, bar
}
package enum LinePattern: String, Codable, CaseIterable, Sendable {
  case solid, dashed, dotted, dashDot
}
package enum Routing: String, Codable, CaseIterable, Sendable {
  case auto, straight, orthogonal, rounded, bezier, polyline
}
package enum Crossings: String, Codable, CaseIterable, Sendable { case normal, bridge, gap }
package enum Side: String, Codable, CaseIterable, Sendable { case top, right, bottom, left }

package struct ArrowStyle: Codable, Sendable, Equatable {
  package init() {}
  package var free: Bool?
  package var pattern: LinePattern?
  package var start, end: ArrowHead?
  package var length, width, dash, spacing, radius: Double?
  package var headFill, headStroke: String?
  package var routing: Routing?
  package func over(_ other: Self) -> Self {
    var result = self
    result.free = free ?? other.free
    result.pattern = pattern ?? other.pattern
    result.start = start ?? other.start
    result.end = end ?? other.end
    result.length = length ?? other.length
    result.width = width ?? other.width
    result.dash = dash ?? other.dash
    result.spacing = spacing ?? other.spacing
    result.radius = radius ?? other.radius
    result.routing = routing ?? other.routing
    result.headFill = headFill ?? other.headFill
    result.headStroke = headStroke ?? other.headStroke
    return result
  }
  package func resolved(_ kind: Relation.Kind, solid: Bool = false) -> Self {
    var result = self
    let uml = free != true
    if uml || pattern == nil {
      result.pattern = [.dependency, .realization].contains(kind) ? .dashed : .solid
    }
    if uml || start == nil {
      result.start = kind == .aggregation ? .diamond : kind == .composition ? .solidDiamond : .plain
    }
    if uml || end == nil {
      switch kind {
      case .generalization, .realization: result.end = .triangle
      case .dependency, .directedAssociation: result.end = solid ? .filled : .open
      default: result.end = .plain
      }
    }
    return result
  }
}
package struct Anchor: Codable, Sendable {
  package var side: Side
  package var fraction: Double?
  package init(_ side: Side, _ fraction: Double? = nil) {
    self.side = side
    self.fraction = fraction
  }
}
package struct ArrowLabel: Codable, Sendable {
  package init() {}
  package var title: String?
  package var position, offset, dx, dy, size: Double?
  package var background, aligned: Bool?
}
extension Diagram {
  package func route(_ id: UUID) -> Route { routes?.first { $0.relationId == id } ?? .empty(id) }
}
extension Project {
  package func endpoints(_ id: UUID, in diagram: Diagram) -> (UUID, UUID)? {
    if let edge = relations[id] { return (edge.from, edge.to) }
    if let edge = links[id] { return (edge.from, edge.to) }
    if let event = diagram.sequence?.orderedEvents.first(where: { $0.id == id }),
      let a = event.from, let b = event.to
    {
      return (a, b)
    }
    return nil
  }
  package func changingRoute(_ id: UUID, in diagram: UUID, _ body: (inout Route) -> Void) throws
    -> Project
  {
    try modifying(diagram) { view, _ in
      guard view.relations.contains(id) else { throw ProjectError("Unknown relation") }
      var routes = view.routes ?? []
      if let i = routes.firstIndex(where: { $0.relationId == id }) {
        body(&routes[i])
      } else {
        var route = Route.empty(id)
        body(&route)
        routes.append(route)
      }
      view.routes = routes
    }
  }
  package func changingLabel(_ id: UUID, in diagram: UUID, _ body: (inout ArrowLabel) -> Void)
    throws -> Project
  {
    let view = try select(diagram.uuidString)
    if var event = view.sequence?.orderedEvents.first(where: { $0.id == id }) {
      var label = event.label ?? ArrowLabel()
      body(&label)
      event.label = label
      return try updatingEvent(event, in: diagram)
    }
    return try changingRoute(id, in: diagram) { route in
      var label = route.label ?? ArrowLabel()
      body(&label)
      route.label = label
    }
  }
  package func crossings(_ mode: Crossings, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, _ in view.crossings = mode }
  }
  package func reconnecting(
    _ id: UUID, in diagram: UUID, from: UUID, to: UUID, reverse: Bool = false
  ) throws -> Project {
    let view = try select(diagram.uuidString)
    if var event = view.sequence?.orderedEvents.first(where: { $0.id == id }) {
      guard event.from != nil, event.to != nil else { throw ProjectError("Missing endpoint") }
      event.from = from
      event.to = to
      if let op = event.operationId,
        let receiver = view.sequence?.participants.first(where: { $0.id == to }),
        receiver.classId != operationsOwner(op)
      {
        event.text = message(event)
        event.operationId = nil
      }
      return try updatingEvent(event, in: diagram)
    }
    guard view.relations.contains(id) else { throw ProjectError("Unknown relation") }
    var copy = document
    if let i = copy.model.relations.firstIndex(where: { $0.id == id }) {
      var edge = copy.model.relations[i]
      edge.from = from
      edge.to = to
      if reverse { (edge.fromEnd, edge.toEnd) = (edge.toEnd, edge.fromEnd) }
      copy.model.relations[i] = edge
    } else if let i = copy.model.links?.firstIndex(where: { $0.id == id }) {
      if copy.model.links?[i].to != to { copy.model.links?[i].point = nil }
      copy.model.links?[i].from = from
      copy.model.links?[i].to = to
    }
    if reverse {
      for i in copy.diagrams.indices {
        guard let j = copy.diagrams[i].routes?.firstIndex(where: { $0.relationId == id }),
          var route = copy.diagrams[i].routes?[j]
        else { continue }
        route.points.reverse()
        (route.source, route.target) = (route.target, route.source)
        if let position = route.label?.position { route.label?.position = 1 - position }
        copy.diagrams[i].routes?[j] = route
      }
    }
    return try Project(document: copy, unknownField: unknownField)
  }
  private func operationsOwner(_ op: UUID) -> UUID? {
    document.model.classes.first { $0.members?.contains { $0.id == op } == true }?.id
  }
}

extension Validator {
  func validateLabel(_ label: ArrowLabel?) throws {
    guard let label else { return }
    try require(
      (0...1).contains(label.position ?? 0.5) && (6...96).contains(label.size ?? 13)
        && [label.dx, label.dy, label.offset].allSatisfy { abs($0 ?? 0) < 1e8 }, "Invalid label")
  }
}

extension Project {
  // A new arrow has a temporary default kind. Never reuse another view's relation
  // based on this kind, since the next gesture may change its type or endpoints.
  package func addingClassArrow(from: UUID, to: UUID, in diagram: UUID) throws -> Project {
    try modifying(diagram) { view, model in
      guard view.type == .class else { throw ProjectError("Expected class diagram") }
      let edge = Relation(id: UUID(), kind: .directedAssociation, from: from, to: to)
      model.relations.append(edge)
      view.relations.append(edge.id)
    }
  }

  package func changingClassArrow(_ id: UUID, in diagram: UUID, _ body: (inout Relation) -> Void)
    throws -> Project
  {
    try modifying(diagram) { view, model in
      guard view.type == .class, view.relations.contains(id),
        let index = model.relations.firstIndex(where: { $0.id == id })
      else { throw ProjectError("Unknown relation") }
      body(&model.relations[index])
    }
  }
}

extension Relation {
  package mutating func setMultiplicity(_ text: String?, source: Bool) {
    var end = (source ? fromEnd : toEnd) ?? .empty()
    end.multiplicity = text
    let value = end.role == nil && end.multiplicity == nil ? nil : end
    if source { fromEnd = value } else { toEnd = value }
  }
}
