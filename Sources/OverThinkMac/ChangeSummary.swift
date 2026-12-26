import Foundation
import OverThinkCore

struct ChangeSummary {
  private(set) var names = [String: String]()
  private func displayName(_ object: JSONObject) -> String? {
    if let name = (object["name"] ?? object["text"]) as? String { return name }
    return (object["kind"] as? String).map(localized)
  }
  mutating func indexNames(_ item: Any) {
    if let object = item as? JSONObject {
      if let id = object["id"] as? String,
        let name = displayName(object)
      {
        names[id] = name
      }
      for child in object.values { indexNames(child) }
    } else if let list = item as? [Any] {
      for child in list { indexNames(child) }
    }
  }
  func title(_ change: Change) -> String {
    let parts = change.path.split(separator: "/").map(String.init)
    let labels = parts.compactMap { names[$0] }
    let field = parts.last ?? ""
    let labelsByField = [
      "name": "Название", "type": "Тип", "kind": "Вид", "label": "Подпись",
      "width": "Ширина", "height": "Высота", "points": "Маршрут", "style": "Стиль",
      "model": "Модель", "relation": "Связь", "geometry": "Положение", "text": "Текст",
      "classes": "Классы", "diagrams": "Диаграммы", "nodes": "Элементы", "members": "Члены класса",
    ]
    if parts.count == 3, parts[1] == "classes", let name = names[field] {
      return "Класс " + name
    }
    let subject =
      labels.isEmpty
      ? (labelsByField[change.category] ?? localized(change.category))
      : labels.joined(separator: " › ")
    return subject
      + (UUID(uuidString: field) == nil ? " · " + (labelsByField[field] ?? localized(field)) : "")
  }
  func describe(_ raw: String?) -> String {
    guard let raw else { return "∅" }
    if let obj = try? jsonObject(Data(raw.utf8)),
      let label = displayName(obj) ?? (obj["elementId"] as? String)
    {
      return names[label] ?? label
    }
    if let text = try? JSONDecoder().decode(String.self, from: Data(raw.utf8)) {
      return names[text] ?? text
    }
    return raw
  }

  // The model declaration and its diagram views form one action in the session inbox.
  static func grouped(_ changes: [Change]) -> [[Change]] {
    let declarations = Set(
      changes.filter {
        $0.kind != "update" && $0.path.hasPrefix("/model/classes/")
          && $0.path.split(separator: "/").count == 3
      }.map(\.path))
    var views = [String: [Change]]()
    var standalone = [Change]()
    for change in changes {
      let parts = change.path.split(separator: "/")
      if change.kind != "update", parts.count == 4, parts[0] == "diagrams", parts[2] == "nodes" {
        let path = "/model/classes/" + parts[3]
        if declarations.contains(path) {
          views[path, default: []].append(change)
          continue
        }
      }
      standalone.append(change)
    }
    return standalone.map { [$0] + (views[$0.path] ?? []) }
  }
}
