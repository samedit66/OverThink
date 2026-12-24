import OverThinkCore
import SwiftUI

enum PropertyTarget: Identifiable {
  case diagram
  case element(UUID)
  case member(UUID)
  case newMember(UUID, Member.Kind)
  case signature(UUID)
  case relation(UUID)
  case note(UUID)
  case event(UUID)
  var id: String { String(describing: self) }
  var title: String {
    switch self {
    case .diagram: localized("Diagram")
    case .element: localized("Element")
    case .member: localized("Member")
    case .newMember(_, let kind):
      localized(
        kind == .operation ? "Add Method…" : kind == .literal ? "Add Literal…" : "Add Field…")
    case .signature: localized("Edit Signature…")
    case .relation: localized("Relation")
    case .note: localized("Note")
    case .event: localized("Event")
    }
  }
}

extension Binding {
  func fallback<T: Sendable>(_ defaultValue: T) -> Binding<T> where Value == T? {
    Binding<T>(get: { wrappedValue ?? defaultValue }, set: { wrappedValue = $0 })
  }
}
extension Binding where Value == String? {
  var optionalText: Binding<String> {
    Binding<String>(get: { wrappedValue ?? "" }, set: { wrappedValue = $0.isEmpty ? nil : $0 })
  }
}

private struct ClassifierPicker: View {
  @Binding var kind: Classifier.Kind
  var body: some View {
    Picker(
      localized("Kind"),
      selection: Binding(
        get: { kind == .abstract ? Classifier.Kind.class : kind },
        set: { kind = $0 }
      )
    ) {
      ForEach(Classifier.Kind.allCases.filter { $0 != .abstract }, id: \.self) {
        Text(localized($0.rawValue)).tag($0)
      }
    }
    if kind == .class || kind == .abstract {
      Toggle(
        localized("Abstract"),
        isOn: Binding(
          get: { kind == .abstract }, set: { kind = $0 ? .abstract : .class }))
    }
  }
}

struct KindPicker<T: RawRepresentable & CaseIterable & Hashable>: View where T.RawValue == String {
  @Binding var kind: T
  var body: some View {
    Picker(localized("Kind"), selection: $kind) {
      ForEach(Array(T.allCases), id: \.self) { Text(localized($0.rawValue)).tag($0) }
    }
  }
}

struct StylePicker: View {
  let names: [String]
  @Binding var value: String?
  var body: some View {
    Picker(localized("Style"), selection: $value) {
      Text(localized("Default")).tag(String?.none)
      ForEach(names, id: \.self) { Text($0).tag(Optional($0)) }
    }
  }
}

struct SourceFields: View {
  @Binding var source: SourceLink?
  var body: some View {
    Section(localized("Source")) {
      Toggle(
        localized("Link to source"),
        isOn: Binding(get: { source != nil }, set: { source = $0 ? .empty() : nil }))
      if let link = Binding($source) {
        TextField(localized("Relative path"), text: link.path)
        TextField(localized("Symbol"), text: link.symbol.optionalText)
        TextField(localized("Line"), value: link.line, format: .number)
        TextField(localized("Column"), value: link.column, format: .number)
      }
    }
  }
}

struct ClassPicker: View {
  let classes: [Classifier]
  @Binding var value: UUID?
  var body: some View {
    Picker(localized("Class"), selection: $value) {
      Text(localized("None")).tag(UUID?.none)
      ForEach(classes, id: \.id) { item in
        Text((item.package.map { $0 + "::" } ?? "") + item.name).tag(Optional(item.id))
      }
    }
  }
}

struct TypeFields: View {
  let classes: [Classifier]
  @Binding var type: ValueType?
  var body: some View {
    ClassPicker(
      classes: classes,
      value: Binding(
        get: { type?.classId },
        set: { id in
          type = id.map {
            var value = ValueType.empty()
            value.text = nil
            value.classId = $0
            return value
          }
        }))
    if type?.classId == nil {
      TextField(
        localized("Type"),
        text: Binding(
          get: { type?.text ?? "" },
          set: { text in
            if text.isEmpty {
              type = nil
            } else {
              var value = ValueType.empty()
              value.text = text
              type = value
            }
          }))
    }
  }
}

struct MemberForm: View {
  @Binding var item: Member
  let classes: [Classifier]
  var body: some View {
    Section {
      TextField(localized("Name"), text: $item.name)
      KindPicker(kind: $item.kind)
      Picker(localized("Visibility"), selection: $item.visibility) {
        Text(localized("Unspecified")).tag(Member.Visibility?.none)
        ForEach(Member.Visibility.allCases, id: \.self) {
          Text(localized($0.rawValue)).tag(Optional($0))
        }
      }
      Toggle(localized("Static"), isOn: $item.isStatic.fallback(false))
      if item.kind == .operation || item.isAbstract == true {
        Toggle(localized("Abstract"), isOn: $item.isAbstract.fallback(false))
      }
    }
    Section(localized(item.kind == .operation ? "Return value" : "Value")) {
      TypeFields(classes: classes, type: $item.type)
      if item.kind != .operation {
        TextField(localized("Default"), text: $item.defaultValue.optionalText)
      }
    }
    ForEach($item.parameters.fallback([]), id: \.id) { $param in
      Section(localized("Parameter")) {
        TextField(localized("Name"), text: $param.name)
        TypeFields(classes: classes, type: $param.type)
        TextField(localized("Default"), text: $param.defaultValue.optionalText)
        Button(localized("Remove Parameter")) {
          item.parameters?.removeAll { $0.id == param.id }
          if item.parameters?.isEmpty == true { item.parameters = nil }
        }
      }
    }
    if item.kind == .operation {
      Button(localized("Add Parameter")) { item.parameters = (item.parameters ?? []) + [.empty()] }
    }
    SourceFields(source: $item.source)
  }
}

struct ClassForm: View {
  @Binding var item: Classifier
  @Binding var node: Node
  let styles: [String]
  let frame: CGRect?
  var body: some View {
    Section(localized("Shared model")) {
      TextField(localized("Name"), text: $item.name)
      ClassifierPicker(kind: $item.kind)
      TextField(localized("Package"), text: $item.package.optionalText)
      TextField(
        localized("Stereotypes"),
        text: Binding(
          get: { item.stereotypes?.joined(separator: ", ") ?? "" },
          set: {
            item.stereotypes = $0.split(separator: ",").map {
              $0.trimmingCharacters(in: .whitespaces)
            }
          }), prompt: Text("service, repository"))
    }
    Section(localized("On this diagram")) {
      StylePicker(names: styles, value: $node.style)
      GeometryFields(node: $node, frame: frame)
      Toggle(localized("Hide attributes"), isOn: $node.hideAttributes.fallback(false))
      Toggle(localized("Hide operations"), isOn: $node.hideOperations.fallback(false))
    }
    SourceFields(source: $item.source)
  }
}

struct RelationForm: View {
  @Binding var edge: Relation
  @Binding var route: Route
  let classes: [Classifier]
  let styles: [String]?
  var body: some View {
    KindPicker(kind: $edge.kind)
    DisclosureGroup(localized("Roles and multiplicities")) {
      endpoint("Source", $edge.from, $edge.fromEnd)
      endpoint("Target", $edge.to, $edge.toEnd)
    }
    if styles != nil {
      Section(localized("Route on this diagram")) {
        if let styles { StylePicker(names: styles, value: $route.style) }
        ForEach(route.points.indices, id: \.self) { i in
          HStack {
            TextField("X", value: $route.points[i].x, format: .number)
            TextField("Y", value: $route.points[i].y, format: .number)
            Button(localized("Remove")) { route.points.remove(at: i) }
          }
        }
        Button(localized("Add Bend")) { route.addPoint() }
      }
    }
  }
  func endpoint(_ label: String, _ id: Binding<UUID>, _ end: Binding<Relation.End?>) -> some View {
    Section(localized(label)) {
      Picker(localized("Class"), selection: id) {
        ForEach(classes, id: \.id) { Text($0.name).tag($0.id) }
      }
      TextField(localized("Role"), text: end.fallback(.empty()).role.optionalText)
      HStack {
        TextField(localized("Multiplicity"), text: end.fallback(.empty()).multiplicity.optionalText)
        Menu {
          ForEach(["1", "0..1", "*", "0..*", "1..*", "n..m"], id: \.self) { m in
            Button(m) { end.fallback(.empty()).multiplicity.wrappedValue = m }
          }
        } label: {
          Image(systemName: "chevron.down")
        }.menuStyle(.borderlessButton).fixedSize()
      }
    }
  }
}

struct Properties: View {
  let editor: Editor
  let embedded: Bool
  let metadata: Bool
  let revision: UUID
  @State private var changed = false
  private func tracked<T>(_ binding: Binding<T>) -> Binding<T> {
    Binding(
      get: { binding.wrappedValue },
      set: { value in
        binding.wrappedValue = value
        changed = true
        if embedded { apply(previewOnly: true) }
      })
  }
  let target: PropertyTarget
  let index: Int
  @State private var draft: OverThinkCore.Document
  @State private var event: SequenceDiagram.Event?
  @State private var signature = ""
  @State private var newMember: Member?
  @State private var route: Route?
  @State private var failure: String?
  @Environment(\.dismiss) private var dismiss

  init(
    editor: Editor, project: Project, index: Int, target: PropertyTarget, embedded: Bool = false,
    metadata: Bool = false
  ) {
    self.metadata = metadata
    self.embedded = embedded
    revision = editor.revision
    self.editor = editor
    self.index = index
    self.target = target
    _draft = State(initialValue: project.document)
    let diagram = project.diagrams[index]
    if case .newMember(_, let kind) = target {
      _newMember = State(initialValue: Member.empty(kind))
    }
    if case .signature(let id) = target, let owner = editor.selection {
      _signature = State(
        initialValue: project.members(of: owner).first { $0.id == id }?.signature ?? "")
    }
    if case .event(let id) = target {
      _event = State(initialValue: diagram.sequence?.orderedEvents.first { $0.id == id })
    }
    if case .relation(let id) = target {
      _route = State(initialValue: diagram.routes?.first { $0.relationId == id } ?? .empty(id))
    }
  }
  var body: some View {
    if embedded {
      VStack(alignment: .leading, spacing: 9) {
        fields
        if let failure { Text(failure).foregroundStyle(.red) }

      }.frame(maxWidth: .infinity, alignment: .leading).onDisappear {
        if changed && editor.revision == revision { editor.rebuild() }
      }.onChange(of: editor.canvasPalette) {
        if changed { apply(previewOnly: true) }
      }.onSubmit { if changed { apply() } }.background(
        CommitOnOutsideClick {
          if changed && !editor.readOnly && revision == editor.revision { apply() }
        })
    } else {
      VStack(alignment: .leading, spacing: 0) {
        Text(target.title).font(.title2.bold()).padding()
        Form { fields }.formStyle(.grouped)
        if let failure { Text(failure).foregroundStyle(.red).padding(.horizontal) }
        HStack {
          Spacer()
          Button(localized("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
          Button(localized("Apply")) { apply() }.keyboardShortcut(.defaultAction)
        }.padding()
      }.frame(width: 490, height: 550)
    }
  }
  var styles: [String] { editor.project?.styleNames ?? [] }
  @ViewBuilder var fields: some View {
    let document = tracked($draft)
    let diagram = document.diagrams[index]
    let classes = draft.model.classes
    switch target {
    case .diagram:
      TextField(localized("Project"), text: $draft.name)
      TextField(localized("Diagram"), text: diagram.name)
      if diagram.wrappedValue.type == .class {
        Picker(localized("Nested classes"), selection: diagram.nesting.fallback(.qualified)) {
          ForEach(Diagram.Nesting.allCases, id: \.self) { Text(localized($0.rawValue)).tag($0) }
        }
      }
      if diagram.wrappedValue.type != .sequence {
        Picker(localized("Crossings"), selection: diagram.crossings.fallback(.normal)) {
          ForEach(Crossings.allCases, id: \.self) { Text(localized($0.rawValue)).tag($0) }
        }
      }
      if let seq = Binding(diagram.sequence) {
        Toggle(localized("Number messages"), isOn: seq.numbered.fallback(false))
        Toggle(localized("Automatic activations"), isOn: seq.autoActivate.fallback(false))
        Toggle(
          localized("Add a reply to new synchronous messages"), isOn: seq.autoReply.fallback(false))
      }
    case .element(let id):
      if let list = Binding(document.model.subjects),
        let i = list.wrappedValue.firstIndex(where: { $0.id == id })
      {
        SubjectFields(item: list[i], diagrams: draft.diagrams, metadata: embedded ? metadata : nil)
        if !metadata, let j = diagram.wrappedValue.nodes.firstIndex(where: { $0.elementId == id }) {
          if !list[i].wrappedValue.actor {
            Picker(
              localized(list[i].wrappedValue.activity == nil ? "system" : "swimlane"),
              selection: diagram.nodes[j].container
            ) {
              Text(localized("None")).tag(UUID?.none)
              ForEach(diagram.wrappedValue.containers ?? [], id: \.id) {
                Text($0.name).tag(Optional($0.id))
              }
            }.onChange(of: diagram.nodes[j].wrappedValue.container) {
              diagram.nodes[j].x.wrappedValue = nil
              diagram.nodes[j].y.wrappedValue = nil
              diagram.nodes[j].pinned.wrappedValue = nil
            }
          }
          if !embedded { StylePicker(names: styles, value: diagram.nodes[j].style) }
        }
      } else if let boxes = Binding(diagram.containers),
        let i = boxes.wrappedValue.firstIndex(where: { $0.id == id })
      {
        if metadata {
          TextField(localized("Description"), text: boxes[i].details.optionalText, axis: .vertical)
        } else {
          TextField(localized("Name"), text: boxes[i].name)
          if diagram.wrappedValue.type == .class {
            Toggle(localized("Collapsed"), isOn: boxes[i].collapsed.fallback(false))
            if boxes[i].wrappedValue.packageId == nil {
              Picker(localized("Parent container"), selection: boxes[i].parentId) {
                Text(localized("None")).tag(UUID?.none)
                ForEach(boxes.wrappedValue.filter { $0.id != id }, id: \.id) {
                  Text($0.name).tag(Optional($0.id))
                }
              }
            }
          }
          TextField(localized("Width"), value: boxes[i].width, format: .number)
          TextField(localized("Height"), value: boxes[i].height, format: .number)
        }
      } else if let i = classes.firstIndex(where: { $0.id == id }),
        let j = diagram.wrappedValue.nodes.firstIndex(where: { $0.elementId == id })
      {
        if !embedded || metadata {
          Picker(
            localized("Enclosing class"), selection: document.model.classes[i].enclosingClassId
          ) {
            Text(localized("None")).tag(UUID?.none)
            ForEach(classes.filter { $0.id != id }, id: \.id) { item in
              Text((item.package.map { $0 + "::" } ?? "") + item.name).tag(Optional(item.id))
            }
          }
        }
        if embedded {
          let item = document.model.classes[i]
          if metadata {
            Text(classes[i].name).font(.headline)
            Text(localized("Package")).font(.caption)
            HStack {
              TextField(localized("Package"), text: item.package.optionalText)
              Menu {
                Button(localized("None")) { item.package.wrappedValue = nil }
                ForEach(diagram.wrappedValue.containers ?? [], id: \.id) { box in
                  Button(box.name) { item.package.wrappedValue = box.name }
                }
              } label: {
                Image(systemName: "chevron.down")
              }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            TagEditor(tags: item.stereotypes)
            TextField(localized("Description"), text: item.details.optionalText, axis: .vertical)
              .lineLimit(2...6)
            SourceFields(source: item.source)
          } else {
            InspectorRow(title: localized("Name")) {
              TextField(localized("Name"), text: item.name).labelsHidden()
            }
            ClassifierPicker(kind: item.kind)
            DisclosureGroup(localized("Position and size")) {
              GeometryFields(node: diagram.nodes[j], frame: editor.preview?.frames[id])
            }
          }
        } else {
          ClassForm(
            item: document.model.classes[i], node: diagram.nodes[j], styles: styles,
            frame: editor.preview?.frames[id])
        }
      } else if let seq = Binding(diagram.sequence),
        let j = seq.wrappedValue.participants.firstIndex(where: { $0.id == id })
      {
        let p = seq.participants[j]
        if metadata {
          TextField(localized("Description"), text: p.details.optionalText, axis: .vertical)
        } else {
          TextField(localized("Name or alias"), text: p.name.optionalText)
          KindPicker(kind: p.kind)
          ClassPicker(classes: classes, value: p.classId)
          TextField("X", value: p.x, format: .number)
          if !embedded { StylePicker(names: styles, value: p.style) }
        }
      }
    case .newMember:
      if let binding = Binding($newMember) { MemberForm(item: binding, classes: classes) }
    case .signature:
      TextField(localized("Signature"), text: $signature, axis: .vertical).font(.body.monospaced())
      Text(localized("One signature per line, for example +find(id: UUID): User")).font(.caption)
    case .member(let id):
      if let i = classes.firstIndex(where: { $0.members?.contains { $0.id == id } == true }),
        let members = Binding(document.model.classes[i].members),
        let j = members.wrappedValue.firstIndex(where: { $0.id == id })
      {
        MemberForm(item: members[j], classes: classes)
      }
    case .relation(let id):
      if let list = Binding(document.model.links),
        let i = list.wrappedValue.firstIndex(where: { $0.id == id })
      {
        LinkFields(link: list[i], subjects: draft.model.subjects ?? [])
      } else if let i = draft.model.relations.firstIndex(where: { $0.id == id }),
        let binding = Binding(tracked($route))
      {
        RelationForm(
          edge: document.model.relations[i], route: binding, classes: classes,
          styles: embedded ? nil : styles)
      }
    case .note(let id):
      if let notes = Binding(diagram.notes),
        let i = notes.wrappedValue.firstIndex(where: { $0.id == id })
      {
        TextField(localized("Text"), text: notes[i].text)
        Picker(
          localized("Attach to"),
          selection: Binding(
            get: { notes[i].wrappedValue.anchorId },
            set: { anchor in
              if let preview = editor.preview {
                notes[i].wrappedValue = preview.reanchoring(notes[i].wrappedValue, to: anchor)
              }
            })
        ) {
          Text(localized("Floating")).tag(UUID?.none)
          ForEach(editor.elements, id: \.id) { Text($0.name).tag(Optional($0.id)) }
        }
        if notes[i].wrappedValue.anchorId != nil {
          Text(localized("Position relative to element")).font(.caption)
        }
        TextField("X", value: notes[i].x, format: .number)
        TextField("Y", value: notes[i].y, format: .number)
        if !embedded { StylePicker(names: styles, value: notes[i].style) }
        Button(localized("Remove Note"), role: .destructive) {
          notes.wrappedValue.remove(at: i)
          apply()
        }
      }
    case .event:
      if let binding = Binding(tracked($event)), let sequence = diagram.wrappedValue.sequence {
        EventForm(
          item: binding, sequence: sequence, classes: classes, styles: embedded ? nil : styles)
      }

    }
  }

  func apply(previewOnly: Bool = false) {
    do {
      var copy = draft
      if case .newMember(let owner, _) = target, let newMember,
        let i = copy.model.classes.firstIndex(where: { $0.id == owner })
      {
        copy.model.classes[i].members = (copy.model.classes[i].members ?? []) + [newMember]
      }
      if case .signature(let id) = target, let project = editor.project,
        let i = copy.model.classes.firstIndex(where: {
          $0.members?.contains { $0.id == id } == true
        }),
        var members = copy.model.classes[i].members,
        let j = members.firstIndex(where: { $0.id == id })
      {
        members[j] = try project.editingSignature(signature, of: members[j])
        copy.model.classes[i].members = members
      }
      if let route {
        var routes = copy.diagrams[index].routes ?? []
        if let i = routes.firstIndex(where: { $0.relationId == route.relationId }) {
          routes[i] = route
          copy.diagrams[index].routes = routes
        } else if route.style != nil || !route.points.isEmpty {
          copy.diagrams[index].routes = routes + [route]
        }
      }
      if case .element(let id) = target,
        let i = copy.model.subjects?.firstIndex(where: { $0.id == id })
      {
        let cleaned = copy.model.subjects?[i].points?.filter { !$0.isEmpty }
        copy.model.subjects?[i].points = cleaned
      }
      if case .element(let id) = target, let project = editor.project {
        copy.reconcilePackage(of: id, from: project.document)
      }
      var result = try Project(document: copy)
      if case .element(let id) = target,
        let box = copy.diagrams[index].containers?.first(where: { $0.id == id }),
        let project = editor.project
      {
        result = try project.framing(box, in: copy.diagrams[index].id)
      }
      if let event { result = try result.updatingEvent(event, in: copy.diagrams[index].id) }
      guard revision == editor.revision else { return }
      if previewOnly {
        editor.preview = try OverThinkCore.Preview(
          project: result, diagram: result.diagrams[index], palette: editor.canvasPalette)
        failure = nil
        return
      }
      try editor.apply(result)
      changed = false
      if !embedded { dismiss() }
    } catch {
      if embedded { editor.rebuild() }
      failure = errorMessage(error)
    }
  }
}

struct GeometryFields: View {
  @Binding var node: Node
  let frame: CGRect?
  var body: some View {
    TextField("X", value: $node.x, format: .number)
    TextField("Y", value: $node.y, format: .number)
    TextField(localized("Width"), value: $node.width, format: .number)
    TextField(localized("Height"), value: $node.height, format: .number)
    Toggle(localized("Pin position"), isOn: $node.pinned.fallback(false)).onChange(
      of: node.pinned
    ) {
      if node.pinned == true, let frame {
        node.x = node.x ?? Double(frame.minX)
        node.y = node.y ?? Double(frame.minY)
      }
    }
  }
}
