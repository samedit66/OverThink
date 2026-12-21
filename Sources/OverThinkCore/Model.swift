import Foundation

package struct SourceLink: Codable, Sendable {
  package var path: String
  package var symbol: String?
  package var line, column: Int?
}

package struct Style: Codable, Sendable, Equatable {
  package init(
    fill: String? = nil, stroke: String? = nil, text: String? = nil, lineWidth: Double? = nil
  ) {
    self.fill = fill
    self.stroke = stroke
    self.text = text
    self.lineWidth = lineWidth
  }
  package var fill, stroke, text: String?
  package var arrow: ArrowStyle?
  package var lineWidth: Double?
}

package struct ValueType: Codable, Sendable {
  package var text: String?
  package var classId: UUID?
}

package struct Parameter: Codable, Sendable {
  package let id: UUID
  package var name: String
  package var type: ValueType?
  package var defaultValue: String?
}

package struct Member: Codable, Sendable {
  package enum Kind: String, Codable, Sendable, CaseIterable { case attribute, operation, literal }
  package enum Visibility: String, Codable, Sendable, CaseIterable {
    case `public` = "+"
    case `private` = "-"
    case protected = "#"
    case package = "~"
  }
  package let id: UUID
  package var name: String
  package var kind: Kind
  package var visibility: Visibility?
  package var isStatic, isAbstract: Bool?
  package var type: ValueType?
  package var defaultValue: String?
  package var parameters: [Parameter]?
  package var source: SourceLink?
}

package struct Classifier: Codable, Sendable {
  package enum Kind: String, Codable, Sendable, CaseIterable {
    case `class`, abstract, interface, enumeration
  }
  package let id: UUID
  package var name: String
  package var kind: Kind
  package var details: String?
  package var package: String?
  package var packageId, enclosingClassId: UUID?
  package var stereotypes: [String]?
  package var members: [Member]?
  package var source: SourceLink?
}

package struct Relation: Codable, Sendable {
  package enum Kind: String, Codable, Sendable, CaseIterable {
    case association, directedAssociation, aggregation, composition, generalization, realization,
      dependency
  }
  package struct End: Codable, Sendable {
    package var role, multiplicity: String?
  }
  package let id: UUID
  package var kind: Kind
  package var from, to: UUID
  package var fromEnd, toEnd: End?
}

package struct Model: Codable, Sendable {
  package var packages: [Package]?
  package var subjects: [Subject]?
  package var links: [UseLink]?
  package var classes: [Classifier]
  package var relations: [Relation]
}

package struct Node: Codable, Sendable {
  package var container: UUID?
  package let elementId: UUID
  package var x, y, width, height: Double?
  package var pinned, hideAttributes, hideOperations: Bool?
  package var hiddenMembers: [UUID]?
  package var style: String?
  package var overrides: Style?
}

package struct Route: Codable, Sendable {
  package var source, target: Anchor?
  package var label: ArrowLabel?
  package var routing: Routing?
  package struct Point: Codable, Sendable {
    package var x, y: Double
    package init(x: Double, y: Double) {
      self.x = x
      self.y = y
    }
  }
  package let relationId: UUID
  package var points: [Point]
  package var style: String?
  package var overrides: Style?
}

package struct Note: Codable, Sendable {
  package var anchorId: UUID? = nil
  package let id: UUID
  package var text: String
  package var x, y: Double?
  package var style: String?
  package var overrides: Style?
}

package struct SequenceDiagram: Codable, Sendable {
  package struct Participant: Codable, Sendable {
    package enum Kind: String, Codable, Sendable, CaseIterable {
      case actor, participant, boundary, control, entity, database, queue
    }
    package let id: UUID
    package var kind: Kind
    package var name: String?
    package var classId: UUID?
    package var details: String?
    package var x: Double?
    package var style: String?
    package var overrides: Style?
  }

  package struct Branch: Codable, Sendable {
    package var condition: String?
    package var events: [Event]
  }

  package struct Event: Codable, Sendable {
    package enum Kind: String, Codable, Sendable, CaseIterable {
      case synchronous, asynchronous, reply, `self`, create, destroy
      case activate, deactivate, note
      case alt, opt, loop, par
    }
    package let id: UUID
    package var kind: Kind
    package var from, to: UUID?
    package var label: ArrowLabel?
    package var operationId: UUID?
    package var text: String?
    package var branches: [Branch]?
    package var gap: Double?
    package var collapsed: Bool?
    package var style: String?
    package var overrides: Style?
    package var messageCount: Int {
      switch kind {
      case .activate, .deactivate, .note: return 0
      case .alt, .opt, .loop, .par:
        return (branches ?? []).reduce(0) { count, branch in
          count + branch.events.reduce(0) { $0 + $1.messageCount }
        }
      default: return 1
      }
    }
  }

  package var participants: [Participant]
  package var events: [Event]
  package var autoActivate, autoReply, numbered: Bool?
}

public struct Diagram: Codable, Sendable {
  package enum Nesting: String, Codable, Sendable, CaseIterable { case qualified, linked, inline }
  package var nesting: Nesting?
  package var crossings: Crossings?
  package var containers: [Container]?
  public enum Kind: String, Codable, Sendable, CaseIterable {
    case `class`, sequence, useCase, activity
  }
  public let id: UUID
  public var name: String
  public let type: Kind
  package var nodes: [Node]
  package var relations: [UUID]
  package var routes: [Route]?
  package var notes: [Note]?
  package var sequence: SequenceDiagram?
  public var nodeCount: Int { sequence?.participants.count ?? nodes.count }
  public var relationCount: Int {
    sequence?.events.reduce(0) { $0 + $1.messageCount } ?? relations.count
  }
}

extension SourceLink {
  package static func empty() -> Self { .init(path: "", symbol: nil, line: nil, column: nil) }
}
extension ValueType {
  package static func empty() -> Self { .init(text: "", classId: nil) }
}
extension Member {
  package static func empty(_ kind: Kind) -> Self {
    .init(id: UUID(), name: "", kind: kind)
  }
}

extension Parameter {
  package static func empty() -> Self { .init(id: UUID(), name: "", type: nil, defaultValue: nil) }
}
extension Relation.End {
  package static func empty() -> Self { .init(role: nil, multiplicity: nil) }
}
extension Route {
  package static func empty(_ relation: UUID) -> Self {
    .init(relationId: relation, points: [], style: nil)
  }
  package mutating func addPoint() { points.append(.init(x: 0, y: 0)) }
}
extension SequenceDiagram.Branch {
  package static func empty() -> Self { .init(condition: nil, events: []) }
}
