import Foundation

extension Project {
  // The CLI schema and transaction parser share this option vocabulary.
  package static let operationKeys: [String: Set<String>] = {
    var map = [String: Set<String>]()
    func add(_ commands: String, _ keys: String) {
      let allowed = Set(keys.split(separator: " ").map(String.init))
      for op in commands.split(separator: " ") { map[String(op)] = allowed }
    }
    add("project.update", "name")
    add("diagram.create", "name type")
    add("diagram.duplicate diagram.update", "diagram name")
    add("diagram.delete", "diagram")
    add(
      "element.create sequence.participant.create container.create", "diagram name type x y fields")
    add(
      "element.update",
      "diagram id name package owner root fields details style pinned width height")
    add("element.move", "diagram id x y pinned")
    add("element.delete", "id cascade")
    add(
      "element.show element.remove container.delete member.toggle relation.remove relation.delete sequence.participant.delete sequence.event.delete",
      "diagram id")
    add(
      "container.update sequence.participant.update",
      "diagram id name details fields style width height")
    add("container.collapse container.expand member.delete", "id")
    add("member.create", "owner class type name visibility fields")
    add("member.update", "id name visibility fields")
    add("member.move", "id index")
    add("relation.create", "diagram from to type label")
    add("relation.update", "diagram id fields label style")
    add(
      "sequence.message.create", "diagram from to type label operation before after fragment branch"
    )
    add("sequence.message.update sequence.event.update", "diagram id fields text style")
    add("sequence.fragment.create", "diagram id type condition")
    add(
      "sequence.branch.create sequence.branch.update sequence.branch.delete",
      "diagram id branch condition")
    add("sequence.event.move", "diagram id before after fragment branch")
    add("style.create style.update", "name newName fill stroke text lineWidth fields")
    add("style.delete", "name")
    add("layout", "diagram mode selection packages nesting")
    return map
  }()
  package static var operations: [String] { operationKeys.keys.sorted() }
}
