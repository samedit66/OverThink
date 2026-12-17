import OverThinkCore
import SwiftUI

struct EventForm: View {
  @Binding var item: SequenceDiagram.Event
  let sequence: SequenceDiagram
  let classes: [Classifier]
  let styles: [String]?
  var kinds: [SequenceDiagram.Event.Kind] {
    if item.branches != nil { return [.alt, .opt, .loop, .par] }
    if item.from == nil { return [.activate, .deactivate, .note] }
    return [.synchronous, .asynchronous, .reply, .self, .create, .destroy]
  }
  var body: some View {
    Picker(localized("Kind"), selection: $item.kind) {
      ForEach(kinds, id: \.self) { Text(localized($0.rawValue)).tag($0) }
    }
    if let branches = Binding($item.branches) {
      Toggle(localized("Collapsed"), isOn: $item.collapsed.fallback(false))
      ForEach(branches.wrappedValue.indices, id: \.self) { i in
        TextField(
          String(format: localized("Guard %lld"), i + 1), text: branches[i].condition.optionalText)
        if branches.wrappedValue.count > 1, branches.wrappedValue[i].events.isEmpty {
          Button(String(format: localized("Remove empty branch %lld"), i + 1)) {
            branches.wrappedValue.remove(at: i)
          }
        }
      }
      if item.kind == .par || item.kind == .alt {
        Button(localized("Add Branch")) { branches.wrappedValue.append(.empty()) }
      }
    } else {
      if item.from != nil { participant("From", $item.from) }
      participant("To", $item.to)
      if item.from != nil {
        OperationPicker(
          sequence: sequence, classes: classes, receiver: item.to, operation: $item.operationId)
      }
      TextField(localized("Text"), text: $item.text.optionalText)
    }
    TextField(localized("Extra gap"), value: $item.gap, format: .number)
    if let styles { StylePicker(names: styles, value: $item.style) }
  }
  func participant(_ name: String, _ binding: Binding<UUID?>) -> some View {
    Picker(localized(name), selection: binding) {
      ForEach(sequence.participants, id: \.id) { p in
        Text(p.name ?? classes.first { $0.id == p.classId }?.name ?? p.id.uuidString).tag(
          Optional(p.id))
      }
    }
  }
}

struct PlacementPicker: View {
  let project: Project
  let diagram: Diagram
  @Binding var destination: EventDestination
  var excluding: UUID?
  var body: some View {
    Picker(localized("Insert"), selection: $destination) {
      Text(localized("End of sequence")).tag(EventDestination.end)
      ForEach(Array((diagram.sequence?.orderedEvents ?? []).enumerated()), id: \.element.id) {
        i, event in
        if event.id != excluding {
          let label = "\(i+1). \(localized(event.kind.rawValue)) " + (event.text ?? "")
          Text(localized("Before ") + label).tag(EventDestination.before(event.id))
          Text(localized("After ") + label).tag(EventDestination.after(event.id))
          if let branches = event.branches {
            ForEach(branches.indices, id: \.self) { j in
              Text(localized("Inside ") + "\(label) · \(j+1) [\(branches[j].condition ?? "")]").tag(
                EventDestination.branch(event.id, j))
            }
          }
        }
      }
    }
  }
}

struct OperationPicker: View {
  let sequence: SequenceDiagram
  let classes: [Classifier]
  let receiver: UUID?
  @Binding var operation: UUID?

  var body: some View {
    let owner = sequence.participants.first { $0.id == receiver }?.classId
    Picker(localized("Operation"), selection: $operation) {
      Text(localized("Free text")).tag(UUID?.none)
      ForEach(classes.filter { owner == nil || owner == $0.id }, id: \.id) { c in
        ForEach((c.members ?? []).filter { $0.kind == .operation }, id: \.id) { m in
          Text(
            c.name + "." + m.name + "(" + (m.parameters ?? []).map(\.name).joined(separator: ", ")
              + ")"
          ).tag(Optional(m.id))
        }
      }
    }.onChange(of: receiver) { operation = nil }
  }
}
