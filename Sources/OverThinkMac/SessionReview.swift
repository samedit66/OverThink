import OverThinkCore
import SwiftUI

struct SessionReview: View {
  @Bindable var editor: Editor
  @Bindable var discussion: Discussion
  let item: LibrarySession
  @Bindable var canvas: Editor
  @AppStorage("theme") private var theme = Theme.system
  @Environment(\.colorScheme) private var scheme
  @State private var measuredCanvas = false
  private enum Page { case inbox, proposal, questions, thread, history }
  private enum Comparison { case before, changes, after }
  @State private var tab = Page.inbox
  @State private var comparison = Comparison.changes
  @State private var alternative: Data?
  @State private var changes = [Change]()
  @State private var details = ChangeSummary()
  @State private var groups = [[Change]]()
  @State private var focused: UUID?
  @State private var retry: Feedback.Message?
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
      let value = comparison == .before ? source : next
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
          if proposal != nil || alternative != nil {
            Picker("Сравнение", selection: $comparison) {
              Text("До").tag(Comparison.before)
              Text("Изменения").tag(Comparison.changes)
              Text("После").tag(Comparison.after)
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 300)
          } else {
            Label("Просмотр диаграммы", systemImage: "eye").foregroundStyle(.secondary)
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
            if !measuredCanvas, $0.width >= 220, $0.height >= 240 {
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
      reviewPanel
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
    .onChange(of: theme.palette(scheme), initial: true) {
      canvas.canvasPalette = theme.palette(scheme)
      canvas.rebuild()
    }
    .onChange(of: canvas.error) {
      if let error = canvas.error {
        editor.error = error
        canvas.error = nil
      }
    }
    .onAppear {
      discussion.current = nil
      display(editor.current, fit: true)
      canvas.selection = nil
      if let id = discussion.requestedComment {
        discussion.requestedComment = nil
        if id != canvas.current { canvas.selection = id }
        tab = .thread
      }
    }
    .onChange(of: canvas.current) {
      canvas.fit()

    }
    .onChange(of: editor.current) { display(editor.current, fit: true) }
    .onChange(of: comparison) { display() }
    .onChange(of: canvas.selection) { if canvas.selection != nil { tab = .thread } }
    .onChange(of: canvas.selectedConnection) {
      if canvas.selectedConnection != nil { tab = .thread }
    }
    .onChange(of: canvas.selectedNote) { if canvas.selectedNote != nil { tab = .thread } }
  }

  private func open(_ page: Page, proposalID: UUID? = nil) {
    discussion.current = proposalID
    alternative = nil
    comparison = .changes
    focused = nil
    canvas.selection = nil
    tab = page
    display()
  }

  private var reviewPanel: some View {
    VStack(spacing: 10) {
      HStack {
        if tab != .inbox && tab != .history {
          Button("К обсуждениям", systemImage: "chevron.left") { open(.inbox) }
            .buttonStyle(.plain).labelStyle(.iconOnly).help("К обсуждениям")
        }
        Text("Обсуждения").font(.headline)
        PendingCount(count: editor.pendingCount)
        Spacer()
        Button("К редактору", systemImage: "xmark") { editor.showProposals = false }
          .buttonStyle(.plain).labelStyle(.iconOnly).help("К редактору")
      }
      if tab == .inbox || tab == .history {
        Picker("Раздел", selection: $tab) {
          Text("Входящие").tag(Page.inbox)
          Text("История").tag(Page.history)
        }.labelsHidden().pickerStyle(.segmented)
      }
      if alternative != nil {
        Label("Предпросмотр варианта. Ответ не изменит модель.", systemImage: "eye")
          .font(.callout).foregroundStyle(Brand.violet)
        Button(proposal == nil ? "К диаграмме" : "Вернуться к предложению") {
          open(proposal == nil ? .inbox : .proposal, proposalID: proposal?.id)
        }
      }
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            switch tab {
            case .inbox: inbox
            case .proposal: summary
            case .questions:
              ForEach(discussion.questions) { q in
                question(q).id(q.id).disabled(item.archived != nil)
                Divider()
              }
            case .thread: thread.disabled(item.archived != nil)
            case .history: history
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.onChange(of: focused) { if let focused { proxy.scrollTo(focused, anchor: .top) } }
      }
      if tab == .proposal, alternative == nil, let proposal {
        Divider()
        InputField(label: "Сообщение агенту (необязательно)", text: text(\.notes, proposal.id))
        if !discussion.answers.isEmpty {
          Text("Вместе с решением будут переданы ответы: \(discussion.answers.count)").font(
            .caption)
        }
        HStack {
          Button(localized("Reject")) { decide(proposal, "Reject") }
          Spacer()
          Button(localized("Accept")) { decide(proposal, "Approve") }.buttonStyle(
            .borderedProminent)
        }.disabled(editor.writeProtected)
      } else if !discussion.answers.isEmpty {
        Button {
          editor.attempt {
            try discussion.submit(editor)
            open(.inbox)
          }
        } label: {
          Label(
            (item.chat == nil ? "Сохранить ответы" : "Отправить ответы") + " · "
              + String(discussion.answers.count), systemImage: "paperplane")
        }.buttonStyle(.borderedProminent).disabled(item.archived != nil)
      }
      Divider()
      Text(
        item.chat.map { "Orca · " + $0.uuidString.prefix(8) }
          ?? "Локально · доступно агенту через MCP"
      )
      .font(.caption).foregroundStyle(.secondary)
    }.padding(14).frame(minWidth: 316, idealWidth: 340, maxWidth: 360)
      .background(.bar)
  }

  private func entry(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(alignment: .top) {
        Image(systemName: symbol).foregroundStyle(Brand.violet).frame(width: 20)
        Text(title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
      }.padding(8).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  private var commentTargets: [UUID] {
    Set(discussion.history.messages.filter { $0.diagram == canvas.current }.compactMap(\.target))
      .filter { $0 != canvas.current }.sorted { $0.uuidString < $1.uuidString }
  }

  private var inbox: some View {
    Group {
      if editor.pendingCount == 0 { Text("Нет предложений и вопросов").foregroundStyle(.secondary) }
      ForEach(editor.proposals) { p in
        entry(p.summary, "square.stack.3d.up") { open(.proposal, proposalID: p.id) }
      }
      ForEach(discussion.questions) { q in
        entry(q.title, "questionmark.circle") { focus(q) }
      }
      Divider()
      entry("Комментарии к диаграмме", "bubble.left") { open(.thread) }
      ForEach(commentTargets, id: \.self) { id in
        entry(details.names[id.uuidString] ?? "Комментарий к объекту", "text.bubble") {
          open(.thread)
          canvas.selection = id
          canvas.reveal(id)
        }
      }
      access
    }
  }

  private func decide(_ p: PendingProposal, _ decision: String) {
    guard alternative == nil, tab == .proposal else { return }
    editor.attempt {
      try discussion.submit(editor, proposal: p, decision: decision)
      open(.inbox)
    }
  }
  private var access: some View {
    Picker(
      "Доступ",
      selection: Binding(
        get: { editor.agentMode },
        set: { mode in editor.updateSession(item) { $0.mode = mode.rawValue } })
    ) {
      ForEach(AgentMode.allCases, id: \.self) { mode in Text(localized(mode.rawValue)).tag(mode) }
    }
    .disabled(item.archived != nil)
  }

  private var summary: some View {
    Group {
      if let proposal {
        Text(proposal.summary).font(.headline)
        ForEach(proposal.warnings, id: \.self) { Text($0).foregroundStyle(.orange) }
        ForEach(groups.indices, id: \.self) { i in
          let group = groups[i]
          let change = group[0]
          Button {
            comparison = change.kind == "delete" ? .before : .changes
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
    comparison = .changes
    tab = .questions
    focused = q.id
    if let i = discussion.drafts.choices[q.id], q.alternatives.indices.contains(i) {
      alternative = q.alternatives[i]
    } else {
      alternative = nil
    }
    display(q.diagram)
    if let id = q.target { canvas.reveal(id) }
  }
  private var thread: some View {
    Group {
      Text(details.names[target.uuidString] ?? canvas.diagram?.name ?? item.name).font(.headline)
      InputField(label: "Комментарий…", text: text(\.comments, target)).id(target)
      if let draft = discussion.drafts.comments[target], !draft.isEmpty {
        Text("Черновик сохранён локально").font(.caption).foregroundStyle(.secondary)
      }
      Button(item.chat == nil ? "Сохранить комментарий" : "Отправить в Orca") {
        editor.attempt {
          try discussion.submit(
            editor, comment: target, diagram: canvas.current, review: discussion.current)
        }
      }
      history
    }
  }
  private var history: some View {
    Group {
      if discussion.history.messages.isEmpty && tab == .history {
        Text("История пуста").foregroundStyle(.secondary)
      }
      ForEach(
        discussion.history.messages.reversed().filter { message in
          tab == .history || message.target == target
        }
      ) { message in
        Divider()
        Text(discussion.deliveryStatus(message)).font(.caption).foregroundStyle(.secondary)
        Text(message.displayText).textSelection(.enabled)
        if !message.sent && item.chat != nil && item.archived == nil {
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
      if comparison == .changes {
        ForEach(changes.indices, id: \.self) { i in
          let c = changes[i]
          if c.kind != "delete", c.category != "geometry",
            let p = c.path.split(separator: "/").reversed().compactMap({
              UUID(uuidString: String($0))
            }).compactMap(position).first
          {
            Button {
              tab = alternative == nil && proposal != nil ? .proposal : .questions
            } label: {
              Image(systemName: c.kind == "create" ? "plus.circle.fill" : "pencil.circle.fill")
                .foregroundStyle(tint(c))
            }.position(p)
          }
        }
      }
      ForEach(commentTargets, id: \.self) { id in
        if let p = position(id) {
          Button {
            canvas.selection = id
            tab = .thread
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
