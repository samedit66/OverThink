import OverThinkCore
import SwiftUI

struct SessionReview: View {
  @Bindable var editor: Editor
  @Bindable var discussion: Discussion
  let item: LibrarySession
  @Bindable var canvas: Editor
  @Environment(\.colorScheme) private var scheme
  @State private var measuredCanvas = false
  @State private var tab = 0
  @State private var before = false
  @State private var alternative: Data?
  @State private var changes = [Change]()
  @State private var details = ChangeSummary()
  @State private var groups = [[Change]]()
  @State private var focused: UUID?
  @State private var retry: Feedback.Message?
  @State private var previousProposal: UUID?
  private var proposal: PendingProposal? { editor.proposals.first { $0.id == discussion.current } }
  private var target: UUID {
    canvas.selection ?? canvas.selectedConnection ?? canvas.selectedNote ?? canvas.current
      ?? item.id
  }
  private func display(_ preferred: UUID? = nil, fit: Bool = false) {
    editor.attempt {
      guard let live = editor.project else { return }
      let next = try alternative.map { try Project(data: $0) } ?? proposal?.candidate ?? live
      let source = proposal?.base ?? live
      changes = try source.changes(to: next)
      groups = ChangeSummary.grouped(changes)
      details = ChangeSummary()
      try details.indexNames(source.object)
      try details.indexNames(next.object)
      let value = before ? source : next
      let id = preferred ?? canvas.current ?? editor.current
      canvas.viewOnly = true
      canvas.project = value
      canvas.current = value.diagrams.first { $0.id == id }?.id ?? value.diagrams.first?.id
      canvas.rebuild()
      if fit { canvas.fit() }
    }
  }
  private func edit(_ body: () -> Void) {
    body()
    editor.attempt { try discussion.persist(item) }
  }
  private func text(_ path: WritableKeyPath<Discussion.Drafts, [UUID: String]>, _ id: UUID)
    -> Binding<String>
  {
    Binding(
      get: { discussion.drafts[keyPath: path][id] ?? "" },
      set: { v in edit { discussion.drafts[keyPath: path][id] = v } })
  }
  var body: some View {
    HSplitView {
      VStack(spacing: 0) {
        HStack {
          Picker("Обсуждение", selection: $discussion.current) {
            Text("Диаграмма").tag(UUID?.none)
            ForEach(editor.proposals) { p in Text(p.summary).tag(Optional(p.id)) }
          }.labelsHidden()
          if proposal != nil || alternative != nil {
            Picker("", selection: $before) {
              Text("Сейчас").tag(true)
              Text("Предложение").tag(false)
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
          }
        }.padding(10).background(.bar)
        CanvasView(
          editor: canvas, preview: canvas.preview, selection: canvas.selectedObjects,
          selectedConnection: canvas.selectedConnection, zoom: canvas.zoom, offset: canvas.offset
        ).background { CanvasGrid(editor: canvas) }.background(Brand.canvas)
          .onGeometryChange(for: CGSize.self) {
            $0.size
          } action: {
            canvas.viewport = $0
            if !measuredCanvas, $0.width > 0, $0.height > 0 {
              measuredCanvas = true
              canvas.fit()
            }
          }
          .overlay(alignment: .topLeading) { markers }
        HStack {
          Text(canvas.diagram?.name ?? "").lineLimit(1)
          Spacer()
          ZoomControls(editor: canvas)
        }.padding(10).background(.bar)
      }.frame(minWidth: 220)
      VStack(spacing: 12) {
        HStack {
          Picker("", selection: $tab) {
            Text("Изменения").tag(0)
            Text("Вопросы · \(discussion.questions.count)").tag(1)
            Image(systemName: "bubble.left.and.bubble.right").tag(2)
          }.labelsHidden().pickerStyle(.segmented)
          Button {
            editor.attempt {
              try discussion.submit(editor)
              alternative = nil
              display()
              if discussion.questions.isEmpty { tab = proposal == nil ? 2 : 0 }
            }
          } label: {
            HStack(spacing: 4) {
              Text(String(discussion.answers.count))
              Image(systemName: "paperplane.fill")
            }
          }.buttonStyle(.borderedProminent).disabled(
            discussion.answers.isEmpty || item.archived != nil
          ).help("Отправить ответы в Orca")
        }
        ScrollViewReader { proxy in
          ScrollView {
            VStack(alignment: .leading, spacing: 12) {
              if tab == 0 {
                summary
              } else if tab == 1 {
                ForEach(discussion.questions) { q in
                  question(q).id(q.id)
                  Divider()
                }
              } else {
                thread
              }
            }.frame(maxWidth: .infinity, alignment: .leading).disabled(item.archived != nil)
          }.onChange(of: focused) { if let focused { proxy.scrollTo(focused, anchor: .top) } }
        }
        if tab == 0, let proposal {
          Divider()
          InputField(label: "Сообщение агенту (необязательно)", text: text(\.notes, proposal.id))
          HStack {
            Button("Reject") { decide(proposal, "Reject") }
            Spacer()
            Button("Approve") { decide(proposal, "Approve") }.buttonStyle(.borderedProminent)
          }.disabled(editor.writeProtected)
        }
        if let chat = item.chat {
          Text("Orca · " + chat.uuidString.prefix(8)).font(.caption).foregroundStyle(.secondary)
        }
        Button("К редактору") {
          editor.showProposals = false
        }
      }.padding(12).frame(minWidth: 316, idealWidth: 340, maxWidth: 440)
    }
    .alert(
      "Проверили чат Orca?",
      isPresented: Binding(get: { retry != nil }, set: { if !$0 { retry = nil } }),
      presenting: retry
    ) { message in
      Button("Повторить отправку") { discussion.deliver(message, editor: editor, item: item) }
      Button("Отмена", role: .cancel) {}
    } message: { _ in
      Text("Подтверждения нет. Если сообщение уже в чате, повтор создаст дубликат.")
    }
    .onChange(of: scheme, initial: true) {
      canvas.canvasPalette = scheme == .dark ? .dark : .editor
      canvas.rebuild()
    }
    .onChange(of: canvas.error) {
      if let error = canvas.error {
        editor.error = error
        canvas.error = nil
      }
    }
    .onAppear {
      if discussion.current == nil { discussion.current = editor.proposals.first?.id }
      tab = proposal != nil ? 0 : discussion.hasQuestions ? 1 : 2
      display(editor.current, fit: true)
      canvas.selection = editor.selection
      canvas.selectedConnection = editor.selectedConnection
    }
    .onChange(of: canvas.current) { canvas.fit() }
    .onChange(of: editor.current) { display(editor.current, fit: true) }
    .onChange(of: tab) {
      if tab == 0 {
        if proposal == nil {
          discussion.current =
            editor.proposals.first { $0.id == previousProposal }?.id ?? editor.proposals.first?.id
        }
        alternative = nil
        before = false
        display()
      }
    }
    .onChange(of: discussion.current) { old, _ in
      if let old { previousProposal = old }
      before = false
      alternative = nil
      display(nil, fit: true)
    }
    .onChange(of: before) { display() }
    .onChange(of: canvas.selection) { if canvas.selection != nil { tab = 2 } }
    .onChange(of: canvas.selectedConnection) { if canvas.selectedConnection != nil { tab = 2 } }
  }
  private func decide(_ p: PendingProposal, _ decision: String) {
    editor.attempt {
      try discussion.submit(editor, proposal: p, decision: decision)
      tab = 2
      display()
    }
  }
  private var summary: some View {
    Group {
      Picker(
        "Доступ",
        selection: Binding(
          get: { editor.agentMode },
          set: { mode in editor.updateSession(item) { $0.mode = mode.rawValue } })
      ) {
        ForEach(AgentMode.allCases, id: \.self) { mode in Text(localized(mode.rawValue)).tag(mode) }
      }
      if let proposal {
        Text(proposal.summary).font(.headline)
        ForEach(proposal.warnings, id: \.self) { Text($0).foregroundStyle(.orange) }
        if alternative != nil {
          Button("Вернуться к предложению") {
            alternative = nil
            display()
          }
        }
        ForEach(groups.indices, id: \.self) { i in
          let group = groups[i]
          let change = group[0]
          Button {
            before = change.kind == "delete"
            let ids = (group.last ?? change).path.split(separator: "/").compactMap {
              UUID(uuidString: String($0))
            }
            display(
              ids.first(where: { id in canvas.project?.diagrams.contains { $0.id == id } == true }))
            if let id = ids.reversed().first(where: { position($0) != nil }) { canvas.reveal(id) }
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Label(
                details.title(change),
                systemImage: change.kind == "create"
                  ? "plus.circle.fill"
                  : change.kind == "delete" ? "minus.circle.fill" : "pencil.circle.fill"
              )
              .foregroundStyle(tint(change)).multilineTextAlignment(.leading)
              ForEach(group.dropFirst(), id: \.path) { view in
                Text(details.title(view)).font(.caption).foregroundStyle(.secondary)
              }
              if change.kind == "update" {
                Text(details.describe(change.before) + " → " + details.describe(change.after)).font(
                  .caption
                ).lineLimit(4)
              }
            }
          }.buttonStyle(.plain)
        }
        DisclosureGroup("Технические подробности") {
          ForEach(changes, id: \.path) { c in
            Text(c.path).font(.caption.monospaced()).textSelection(.enabled)
          }
        }
      } else {
        Text(localized("No pending proposals"))
      }
    }
  }
  private func question(_ q: ReviewRecord.Question) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Button {
        focus(q)
      } label: {
        Label(q.title, systemImage: "questionmark.circle.fill").font(.headline)
          .multilineTextAlignment(.leading)
      }.buttonStyle(.borderless)
      if let detail = q.detail { Text(detail) }
      if !q.options.isEmpty {
        ForEach(Array(q.options.indices) + [-1], id: \.self) { i in
          Button {
            edit {
              discussion.drafts.choices[q.id] = discussion.drafts.choices[q.id] == i ? nil : i
            }
            focus(q)
          } label: {
            Label(
              i < 0 ? "Свой вариант" : q.options[i],
              systemImage: discussion.drafts.choices[q.id] == i ? "checkmark.circle.fill" : "circle"
            ).multilineTextAlignment(.leading)
          }.buttonStyle(.borderless)
        }
      }
      if q.options.isEmpty || discussion.drafts.choices[q.id] == -1 {
        InputField(label: "Ответ…", text: text(\.text, q.id)).id(q.id)
      }
    }
  }
  private func focus(_ q: ReviewRecord.Question) {
    let owner = discussion.records.first { $0.questions.contains { $0.id == q.id } }
    discussion.current = owner?.candidate == nil ? nil : owner?.id
    before = false
    tab = 1
    focused = q.id
    Task { @MainActor in
      if let i = discussion.drafts.choices[q.id], q.alternatives.indices.contains(i) {
        alternative = q.alternatives[i]
      } else {
        alternative = nil
      }
      display(q.diagram)
      if let id = q.target { canvas.reveal(id) }
    }
  }
  private var thread: some View {
    Group {
      Text(details.names[target.uuidString] ?? canvas.diagram?.name ?? item.name).font(.headline)
      InputField(label: "Комментарий…", text: text(\.comments, target)).id(target)
      Button("Отправить комментарий") {
        editor.attempt {
          try discussion.submit(
            editor, comment: target, diagram: canvas.current, review: discussion.current)
        }
      }
      ForEach(
        discussion.history.messages.reversed().filter { message in
          target == canvas.current || message.target == target || message.target == nil
        }
      ) { message in
        Divider()
        Text(message.text).textSelection(.enabled)
        if !message.sent && item.chat != nil {
          Button(message.uncertain ? "Проверить чат перед повтором…" : "Повторить отправку") {
            if message.uncertain {
              retry = message
            } else {
              discussion.deliver(message, editor: editor, item: item)
            }
          }.disabled(
            discussion.sending.contains(message.id)
              || (message.chat != nil && message.chat != item.chat))
        }
        ForEach(discussion.records.filter { $0.replyTo == message.id }) { r in
          Text(r.summary).foregroundStyle(Brand.violet)
        }
      }
    }
  }
  private func tint(_ c: Change) -> Color {
    c.kind == "create" ? .green : c.kind == "delete" ? .red : .orange
  }
  private func position(_ id: UUID) -> CGPoint? {
    guard let preview = canvas.preview else { return nil }
    var pt: CGPoint
    if let frame = preview.frames[id] ?? preview.noteFrames[id] ?? preview.containerFrames[id] {
      pt = CGPoint(x: frame.maxX, y: frame.minY)
    } else if let points = preview.connectionPoints(id),
      let segment = zip(points, points.dropFirst()).max(by: {
        hypot($0.0.x - $0.1.x, $0.0.y - $0.1.y) < hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y)
      })
    {
      pt = CGPoint(x: (segment.0.x + segment.1.x) / 2, y: (segment.0.y + segment.1.y) / 2)
    } else {
      return nil
    }
    return CGPoint(
      x: canvas.offset.width + pt.x * canvas.zoom, y: canvas.offset.height + pt.y * canvas.zoom)
  }
  private var markers: some View {
    ZStack(alignment: .topLeading) {
      if !before {
        ForEach(changes.indices, id: \.self) { i in
          let c = changes[i]
          if c.kind != "delete", c.category != "geometry",
            let p = c.path.split(separator: "/").reversed().compactMap({
              UUID(uuidString: String($0))
            }).compactMap(position).first
          {
            Button {
              tab = 0
            } label: {
              Image(systemName: c.kind == "create" ? "plus.circle.fill" : "pencil.circle.fill")
                .foregroundStyle(tint(c))
            }.position(p)
          }
        }
      }
      ForEach(
        Set(
          discussion.history.messages.filter { $0.diagram == canvas.current }.compactMap(\.target)
        ).sorted(by: { $0.uuidString < $1.uuidString }), id: \.self
      ) { id in
        if let p = position(id) {
          Button {
            canvas.selection = id
            tab = 2
          } label: {
            Image(systemName: "bubble.left.circle.fill").foregroundStyle(.blue)
          }.position(x: p.x, y: p.y + 22)
        }
      }
      ForEach(discussion.questions) { q in
        if let id = q.target, let p = position(id), q.diagram == nil || q.diagram == canvas.current
        {
          Button {
            focus(q)
          } label: {
            Image(systemName: "questionmark.circle.fill").foregroundStyle(Brand.violet)
          }.position(x: p.x + 20, y: p.y)
        }
      }
    }.buttonStyle(.plain).font(.title2).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
  }
}
