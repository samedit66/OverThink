import Foundation

extension Member {
  static func parse(_ line: String) throws -> Member {
    var parser = SignatureParser(rest: line[...])
    return try parser.parse()
  }
}

private struct SignatureParser {
  var rest: Substring
  private let bad = ProjectError("Invalid signature")

  mutating func parse() throws -> Member {
    guard !rest.contains(where: \.isNewline) else { throw bad }
    let abstract = removeSuffix(" {abstract}")
    let isStatic = removeSuffix(" {static}")
    let visibility = Member.Visibility(rawValue: String(rest.prefix(1)))
    if visibility != nil { rest.removeFirst() }
    let name = try identifier()
    var parameters: [Parameter]?
    if take("(") {
      var args: [Parameter] = []
      if !take(")") {
        repeat {
          let parameter = try identifier()
          let type = try optionalType()
          let value = take("=") ? try expression() : nil
          args.append(Parameter(id: UUID(), name: parameter, type: type, defaultValue: value))
        } while take(",")
        guard take(")") else { throw bad }
      }
      parameters = args
    }
    let type = try optionalType()
    let value = parameters == nil && take("=") ? try expression() : nil
    guard rest.isEmpty else { throw bad }
    return Member(
      id: UUID(), name: name, kind: parameters == nil ? .attribute : .operation,
      visibility: visibility, isStatic: isStatic ? true : nil, isAbstract: abstract ? true : nil,
      type: type, defaultValue: value, parameters: parameters, source: nil)
  }

  private mutating func removeSuffix(_ suffix: String) -> Bool {
    guard rest.hasSuffix(suffix) else { return false }
    rest.removeLast(suffix.count)
    return true
  }

  private mutating func take(_ character: Character) -> Bool {
    rest = rest.drop(while: \.isWhitespace)
    guard rest.first == character else { return false }
    rest.removeFirst()
    return true
  }

  private mutating func identifier() throws -> String {
    let name = rest.prefix { !":=,()[]{}<>\"'".contains($0) }
    rest.removeFirst(name.count)
    let text = name.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { throw bad }
    return text
  }

  private mutating func optionalType() throws -> ValueType? {
    guard take(":") else { return nil }
    return ValueType(text: try expression(), classId: nil)
  }

  // Only delimiters outside nested types and literals belong to the signature.
  private mutating func expression() throws -> String {
    let input = rest
    var closing: [Character] = []
    var quote: Character?
    while let c = rest.first {
      if let delimiter = quote {
        rest.removeFirst()
        if c == "\\", !rest.isEmpty { rest.removeFirst() } else if c == delimiter { quote = nil }
        continue
      }
      if rest.hasPrefix("=>") || rest.hasPrefix("->") {
        rest.removeFirst(2)
        continue
      }
      if closing.isEmpty && ",)=".contains(c) { break }
      switch c {
      case "'", "\"": quote = c
      case "(": closing.append(")")
      case "[": closing.append("]")
      case "{": closing.append("}")
      case "<": closing.append(">")
      case ")", "]", "}", ">":
        guard closing.popLast() == c else { throw bad }
      default: break
      }
      rest.removeFirst()
    }
    let text = input[..<rest.startIndex].trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty, closing.isEmpty, quote == nil else { throw bad }
    return text
  }
}
