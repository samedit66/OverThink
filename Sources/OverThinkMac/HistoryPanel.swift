import OverThinkCore
import SwiftUI

struct HistoryPanel: View {
  @Bindable var editor: Editor
  @Environment(\.dismiss) private var dismiss
  @State private var entries = [HistoryEntry]()
  @State private var proposals = [Proposal]()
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
  @State private var keep = 50
  @State private var confirmPrune = false
  @State private var size = ""
  @State private var geometry = true
  @State private var styles = true
  @State private var filter = false
  @State private var name = ""
  @State private var problem: String?
  @State private var confirmRestore = false
  private var proposal: Proposal? { proposals.first { $0.id == selected } }
  private var entry: HistoryEntry? { entries.first { $0.id == selected } }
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
  private func refresh() {
    guard let file = editor.file else { return }
    run {
      entries = try file.history.entries.reversed()
      size = ByteCountFormatter.string(fromByteCount: try file.history.bytes, countStyle: .file)
      proposals = try file.history.proposals.reversed()
      editor.pendingProposals = !proposals.isEmpty
      selected = proposals.first?.id ?? entries.first?.id
      load()
    }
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
    before = nil
    after = nil
    image = nil
    changes = []
    guard let h = editor.file?.history else { return }
    run {
      if let proposal {
        before = try h.load(proposal.base)
        after = try h.load(proposal.candidate)
      } else if let entry {
        after = try h.load(entry.snapshot)
        before =
          try entry.parent.flatMap { id in
            try entries.first(where: { $0.id == id }).map { try h.load($0.snapshot) }
          } ?? after
      }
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
  private func apply(_ revert: Bool = false) {
    guard let file = editor.file, let current = editor.project, let after else { return }
    run {
      if let proposal, let before {
        let merged = try current.merging(from: before, to: after)
        _ = try merged.diagrams.map { try OverThinkCore.Preview(project: merged, diagram: $0) }
        try editor.commitReviewed(
          merged, summary: proposal.summary, source: "agent", accepting: proposal.id)
        editor.pendingProposals = try !file.history.proposals.isEmpty
      } else if let entry {
        let target = try revert ? file.history.reverting(entry.id.uuidString, in: current) : after
        try editor.commitReviewed(
          target,
          summary: localized(revert ? "Revert change" : "Restore version") + " · " + entry.summary,
          source: "restore")
      }
      dismiss()
    }
  }
  private var timeline: some View {
    VStack(alignment: .leading) {
      Toggle(localized("Current diagram only"), isOn: $filter)
      List(selection: $selected) {
        if !proposals.isEmpty {
          Section(localized("Proposals")) {
            ForEach(proposals) { p in
              Label(localized(p.summary), systemImage: "sparkles").tag(p.id)
            }
          }
        }
        Section(localized("Versions")) {
          ForEach(entries.filter { !filter || $0.diagrams.contains(editor.current ?? UUID()) }) {
            e in
            VStack(alignment: .leading, spacing: 4) {
              Label(localized(e.summary), systemImage: e.checkpoint ? "bookmark.fill" : "clock")
              Text(e.date.formatted() + " · " + localized(e.source)).font(.caption).foregroundStyle(
                .secondary)
            }.tag(e.id).padding(.vertical, 3)
          }
        }
      }.listStyle(.sidebar)
      HStack {
        TextField(localized("Checkpoint name"), text: $name)
        Button(localized("Create checkpoint"), systemImage: "bookmark") {
          run {
            try editor.checkpoint(name)
            name = ""
            refresh()
          }
        }.labelStyle(.iconOnly).disabled(
          name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || editor.readOnly)
      }
      HStack {
        Text(size).foregroundStyle(.secondary)
        Spacer()
        Menu(localized("Prune history")) {
          ForEach([10, 50, 100], id: \.self) { n in
            Button(localized("Keep recent versions") + " · " + String(n)) {
              keep = n
              confirmPrune = true
            }
          }
        }.fixedSize().disabled(editor.readOnly || entries.isEmpty)
      }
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
            run {
              if let file = editor.file {
                try file.withWriter { try file.history.dismiss(proposal.id) }
                refresh()
              }
            }
          }
          Button(localized("Accept")) { apply() }.buttonStyle(.borderedProminent)
        } else if let entry {
          Button(localized("Revert change")) { apply(true) }.disabled(
            !entries.contains { $0.id == entry.parent })
          Button(localized("Restore version")) { confirmRestore = true }
        }
      }.disabled(editor.readOnly || after == nil)
    }
  }
  var body: some View {
    VStack {
      HStack {
        Text(localized("Project history")).font(.title2.bold())
        Spacer()
        Picker(localized("Agent access"), selection: $editor.agentMode) {
          ForEach(AgentMode.allCases, id: \.self) { mode in Text(localized(mode.rawValue)).tag(mode)
          }
        }.fixedSize()
        Button(localized("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Divider()
      HStack(spacing: 18) {
        timeline
        Divider()
        review
      }
    }.padding(20).frame(minWidth: 870, minHeight: 580)
      .onAppear { refresh() }
      .onChange(of: selected) { load() }
      .onChange(of: diagram) { render() }
      .onChange(of: page) { render() }
      .onChange(of: categories) { render() }
      .alert(localized("Prune history"), isPresented: $confirmPrune) {
        Button(localized("Prune history"), role: .destructive) {
          run {
            if let file = editor.file {
              try file.withWriter { try file.history.prune(keeping: keep) }
              refresh()
            }
          }
        }
        Button(localized("Cancel"), role: .cancel) {}
      } message: {
        Text(localized("Remove older automatic versions? Checkpoints will be kept."))
      }
      .alert(localized("Restore version"), isPresented: $confirmRestore) {
        Button(localized("Restore version"), role: .destructive) { apply() }
        Button(localized("Cancel"), role: .cancel) {}
      } message: {
        Text(localized("Restore the entire project as a new version?"))
      }
      .alert(
        localized("Project history"),
        isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
      ) {
        Button("OK") { problem = nil }
      } message: {
        Text(problem ?? "")
      }
  }
}
