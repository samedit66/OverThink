import OverThinkCore
import SwiftUI

struct ProposalsPanel: View {
  @Bindable var editor: Editor
  @Environment(\.dismiss) private var dismiss
  @State private var selected: UUID?
  @State private var before: Project?
  @State private var after: Project?
  @State private var names = [String: String]()
  @State private var changes = [Change]()
  @State private var diagram: UUID?
  @State private var image: NSImage?
  @State private var page = 1
  @State private var model = true
  @State private var relations = true
  @State private var geometry = true
  @State private var styles = true
  @State private var problem: String?
  private var proposal: PendingProposal? { editor.proposals.first { $0.id == selected } }
  private var categories: Set<String> {
    var set = Set<String>()
    if model { set.insert("model") }
    if relations { set.insert("relation") }
    if geometry { set.insert("geometry") }
    if styles { set.insert("style") }
    return set
  }
  private var diagrams: [Diagram] {
    let list = after?.diagrams ?? []
    return list + (before?.diagrams ?? []).filter { d in !list.contains { $0.id == d.id } }
  }
  private func run(_ body: () throws -> Void) {
    do { try body() } catch { problem = errorMessage(error) }
  }
  private func indexNames(_ item: Any) {
    if let object = item as? JSONObject {
      if let id = object["id"] as? String,
        let name = (object["name"] ?? object["text"] ?? object["kind"]) as? String
      {
        names[id] = name
      }
      object.values.forEach(indexNames)
    } else if let list = item as? [Any] {
      list.forEach(indexNames)
    }
  }
  private func title(_ change: Change) -> String {
    let parts = change.path.split(separator: "/").map(String.init)
    let labels = parts.compactMap { names[$0] }
    let field = parts.last ?? ""
    let prefix = change.kind == "create" ? "+ " : change.kind == "delete" ? "− " : "• "
    let subject = labels.isEmpty ? localized(change.category) : labels.joined(separator: " › ")
    return prefix + subject + (UUID(uuidString: field) == nil ? " · " + localized(field) : "")
  }
  private func describe(_ raw: String?) -> String {
    guard let raw else { return "∅" }
    if let obj = try? jsonObject(Data(raw.utf8)),
      let label = (obj["name"] ?? obj["text"] ?? obj["kind"] ?? obj["elementId"]) as? String
    {
      return names[label] ?? label
    }
    if let text = try? JSONDecoder().decode(String.self, from: Data(raw.utf8)) {
      return names[text] ?? text
    }
    return raw
  }
  private func load() {
    image = nil
    changes = []
    before = proposal?.base
    after = proposal?.candidate
    run {
      if let before, let after {
        names = [:]
        try indexNames(after.object)
        try indexNames(before.object)
        changes = try before.changes(to: after)
      }
      diagram = diagrams.first(where: { $0.id == editor.current })?.id ?? diagrams.first?.id
      render()
    }
  }
  private func render() {
    image = nil
    guard let diagram, let before, let after else { return }
    let id = diagram.uuidString
    if page == 1 {
      if let data = try? before.comparison(to: after, selector: id, categories: categories) {
        image = NSImage(data: data)
      }
    } else {
      let project = page == 0 ? before : after
      if let view = try? project.select(id),
        let data = try? OverThinkCore.Preview(project: project, diagram: view).render(format: "png")
      {
        image = NSImage(data: data)
      }
    }
  }
  private var sidebar: some View {
    VStack(alignment: .leading) {
      List(editor.proposals, selection: $selected) { p in
        VStack(alignment: .leading, spacing: 4) {
          Label(localized(p.summary), systemImage: "sparkles")
          Text(p.date.formatted()).font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 3)
      }.listStyle(.sidebar)
      Text(localized("Proposals are discarded when the project closes."))
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }.frame(width: 245)
  }
  private var review: some View {
    VStack {
      HStack {
        Picker("", selection: $diagram) {
          ForEach(diagrams, id: \.id) { d in Text(d.name).tag(Optional(d.id)) }
        }.labelsHidden()
        Picker("", selection: $page) {
          Text(localized("Before")).tag(0)
          Text(localized("Changes")).tag(1)
          Text(localized("After")).tag(2)
        }.pickerStyle(.segmented).labelsHidden()
      }
      ZStack {
        Color.white
        if let image {
          Image(nsImage: image).resizable().scaledToFit().padding(10)
        } else {
          Text(localized("No preview")).foregroundStyle(.secondary)
        }
      }.clipShape(RoundedRectangle(cornerRadius: 10))
      HStack {
        Toggle(localized("Structure"), isOn: $model)
        Toggle(localized("Relations"), isOn: $relations)
        Toggle(localized("Geometry"), isOn: $geometry)
        Toggle(localized("Styles"), isOn: $styles)
        Spacer()
        Text(
          localized("Changes") + " · "
            + String(changes.filter { categories.contains($0.category) }.count))
      }
      if let proposal {
        ForEach(proposal.warnings, id: \.self) { Text($0).foregroundStyle(.orange) }
      }
      List(changes.filter { categories.contains($0.category) }, id: \.path) { change in
        VStack(alignment: .leading) {
          Text(title(change)).font(.caption.bold()).help(change.path).textSelection(.enabled)
          Text(describe(change.before) + " → " + describe(change.after)).lineLimit(3).textSelection(
            .enabled)
        }
      }.frame(height: 145)
      HStack {
        Spacer()
        if let proposal {
          Button(localized("Reject")) {
            editor.discardProposal(proposal)
            selected = editor.proposals.first?.id
          }
          Button(localized("Accept")) {
            run {
              try editor.accept(proposal)
              dismiss()
            }
          }.buttonStyle(.borderedProminent)
        }
      }.disabled(editor.readOnly || after == nil)
    }
  }
  var body: some View {
    VStack {
      HStack {
        Text(localized("Agent proposals")).font(.title2.bold())
        Spacer()
        Picker(localized("Agent access"), selection: $editor.agentMode) {
          ForEach(AgentMode.allCases, id: \.self) { mode in Text(localized(mode.rawValue)).tag(mode)
          }
        }.fixedSize()
        Button(localized("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Divider()
      HStack(spacing: 18) {
        if editor.proposals.isEmpty {
          ContentUnavailableView(localized("No pending proposals"), systemImage: "tray")
        } else {
          sidebar
          Divider()
          review
        }
      }
    }.padding(20).frame(minWidth: 870, minHeight: 580)
      .onAppear { selected = editor.proposals.first?.id }
      .onChange(of: selected) { load() }
      .onChange(of: diagram) { render() }
      .onChange(of: page) { render() }
      .onChange(of: categories) { render() }
      .alert(
        localized("Agent proposals"),
        isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
      ) {
        Button("OK") { problem = nil }
      } message: {
        Text(problem ?? "")
      }
  }
}
