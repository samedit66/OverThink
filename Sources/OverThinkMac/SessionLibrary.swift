import OverThinkCore
import SwiftUI

private struct Viewport: Codable, Equatable {
  let diagram: UUID?
  let zoom: Double
  let offset: CGSize
}
extension Editor {
  func openSessionLink(_ url: URL) {
    guard url.scheme == "overthink", url.host == "session",
      let id = UUID(uuidString: url.lastPathComponent), canReplace()
    else { return }
    attempt {
      if library?.id != id { try enter(LibrarySession.load(id)) }
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      if let selector = query.first(where: { $0.name == "diagram" })?.value {
        current = try project?.select(selector).id
        fit()
      }
      showProposals = query.contains { $0.name == "review" }
    }
  }
  func rememberViewport() {
    guard let library else { return }
    let next = Viewport(diagram: current, zoom: zoom, offset: offset)
    let key = "viewport." + library.id.uuidString
    if let data = try? JSONEncoder().encode(next), UserDefaults.standard.data(forKey: key) != data {
      UserDefaults.standard.set(data, forKey: key)
    }
  }
  func attach(_ item: LibrarySession) {
    agentMode = AgentMode(rawValue: item.mode) ?? .observe
    attempt { try discussion.reload(item, editor: self) }
    if let data = UserDefaults.standard.data(forKey: "viewport." + item.id.uuidString),
      let saved = try? JSONDecoder().decode(Viewport.self, from: data), let id = saved.diagram,
      project?.diagrams.contains(where: { $0.id == id }) == true
    {
      current = id
      zoom = saved.zoom
      offset = saved.offset
      restoredViewport = true
    }
  }
  func enter(_ item: LibrarySession) throws {
    let file = try item.projectFile()
    reset(file.project, file: file)
  }
  func refreshLibrary() {
    rememberViewport()
    do {
      var list = try LibrarySession.list()
      for i in list.indices where list[i].archived == nil && list[i].removed {
        list[i].archived = "Worktree удалён"
        try list[i].save()
      }
      if sessions != list { sessions = list }
      guard let library, let item = list.first(where: { $0.id == library.id }) else { return }
      if library != item {
        self.library = item
        agentMode = AgentMode(rawValue: item.mode) ?? .observe
      }
      try discussion.reload(item, editor: self)
    } catch { if self.error == nil { self.error = errorMessage(error) } }
  }
  func updateSession(_ item: LibrarySession, _ body: (inout LibrarySession) throws -> Void) {
    attempt {
      var fresh = try LibrarySession.load(item.id)
      try body(&fresh)
      try fresh.save()
      refreshLibrary()
    }
  }
}
struct SessionLibrary: View {
  @Bindable var editor: Editor
  @State private var archived = false
  @State private var search = ""
  @State private var editing: UUID?
  @State private var name = ""
  @State private var chats = [Orca.Chat]()
  @State private var binding: LibrarySession?
  @State private var collapsed = false

  private var visibleSessions: [LibrarySession] {
    editor.sessions.filter { item in
      (item.archived != nil) == archived
        && (search.isEmpty
          || (item.name + " " + (item.worktree ?? "")).localizedCaseInsensitiveContains(search))
    }
  }

  var body: some View {
    VStack(spacing: 6) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(Brand.sub)
        TextField("Поиск", text: $search).textFieldStyle(.plain)
      }.padding(.horizontal, 9).frame(height: 34).background(
        Brand.paper, in: RoundedRectangle(cornerRadius: 7)
      )
      .overlay { RoundedRectangle(cornerRadius: 7).stroke(Brand.line) }
      HStack {
        Text(archived ? "Архив" : "Сессии").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(Brand.sub)
        Spacer()
        Menu("Файлы", systemImage: "ellipsis") {
          Button(localized("Open…")) { editor.choose() }
          Button("Импортировать в сессию…") { editor.choose(importing: true) }
          if editor.project != nil { Button(localized("Styles")) { editor.stylesTab = true } }
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        Button("Новая сессия", systemImage: "plus") { editor.newSession() }.help("Новая сессия")
      }.labelStyle(.iconOnly).buttonStyle(.plain).frame(height: 30).padding(.horizontal, 6)
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment: .leading, spacing: 2) {
            if editor.project != nil && editor.library == nil && !archived {
              Label(
                editor.file?.url.lastPathComponent ?? editor.project?.name ?? "", systemImage: "doc"
              )
              .lineLimit(1).fontWeight(.medium).padding(5)
              diagrams
            }
            ForEach(visibleSessions) { item in
              row(item)
              if editor.library?.id == item.id && !collapsed { diagrams }
            }
            if visibleSessions.isEmpty && (archived || !search.isEmpty || editor.project == nil) {
              Text(
                !search.isEmpty
                  ? "Сессии не найдены" : archived ? "Архив пуст" : "Нет активных сессий"
              )
              .foregroundStyle(.secondary).padding(8)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: editor.current) { if let id = editor.current { reader.scrollTo(id) } }
        .onChange(of: editor.editingDiagram) {
          if editor.editingDiagram == .choose { revealCurrent() }
        }
        .onChange(of: editor.library?.id, initial: true) { revealCurrent() }
        .onChange(of: editor.library?.archived) { revealCurrent() }
      }
      Divider()
      Button(
        archived ? "К активным сессиям" : "Архив",
        systemImage: archived ? "arrow.left" : "archivebox"
      ) { archived.toggle() }
      .buttonStyle(.plain).foregroundStyle(Brand.sub).frame(
        maxWidth: .infinity, alignment: .leading
      ).padding(6)
    }.padding(12).background(Brand.side).confirmationDialog(
      "Чат Orca", isPresented: Binding(get: { binding != nil }, set: { if !$0 { binding = nil } }),
      presenting: binding
    ) { item in
      ForEach(chats) { chat in
        Button(chat.label) { editor.updateSession(item) { $0.chat = chat.id } }
      }
      Button("Отвязать чат") { editor.updateSession(item) { $0.chat = nil } }
    }
  }
  private func row(_ item: LibrarySession) -> some View {
    let selected = editor.library?.id == item.id
    return HStack(spacing: 6) {
      Button {
        activate(item)
      } label: {
        Image(systemName: selected && !collapsed ? "chevron.down" : "chevron.right")
          .font(.caption2).foregroundStyle(.secondary).frame(width: 10)
      }.buttonStyle(.plain).accessibilityLabel(
        (selected && !collapsed ? "Свернуть " : "Открыть ") + item.name)
      Image(systemName: "bubble.left.and.bubble.right").foregroundStyle(Brand.violet)
        .accessibilityHidden(true).onTapGesture { activate(item) }
      if editing == item.id {
        TextField("Название", text: $name).onSubmit {
          editor.updateSession(item) { $0.name = name }
          editing = nil
        }.onExitCommand { editing = nil }
      } else {
        Text(item.name).fontWeight(.medium).lineLimit(2).frame(
          maxWidth: .infinity, alignment: .leading
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { rename(item) }
        .onTapGesture { activate(item) }
      }
      Spacer(minLength: 0)
      if selected && editor.pendingCount > 0 {
        Button {
          editor.showProposals = true
        } label: {
          PendingCount(count: editor.pendingCount)
        }
        .buttonStyle(.plain).help("Обсуждения")
      }
      Menu("Действия сессии", systemImage: "ellipsis") { actions(item) }
        .menuIndicator(.hidden).menuStyle(.borderlessButton).labelStyle(.iconOnly).fixedSize()
    }.padding(.horizontal, 5).frame(minHeight: 32).contentShape(Rectangle())
      .help([item.name, item.archived, item.worktree].compactMap { $0 }.joined(separator: " · "))
      .contextMenu { actions(item) }
  }

  private var diagrams: some View {
    VStack(alignment: .leading, spacing: 2) { DiagramBrowser(editor: editor) }
      .padding(.leading, 17)
  }

  private func revealCurrent() {
    archived = editor.library?.archived != nil
    collapsed = false
    search = ""
  }

  @ViewBuilder private func actions(_ item: LibrarySession) -> some View {
    if archived {
      Button("Восстановить", systemImage: "arrow.uturn.backward") { editor.restoreSession(item) }
    } else {
      Button("Переименовать") { rename(item) }
      Button("Привязать worktree…") {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
          editor.updateSession(item) { try $0.bind(url.path) }
        }
      }
      if let path = item.worktree {
        Button("Отвязать worktree") { editor.updateSession(item) { try $0.bind(nil) } }
        Button("Открыть в Orca") {
          Task { do { try await Orca.open(path) } catch { editor.error = errorMessage(error) } }
        }
        Button("Выбрать чат Orca…") {
          Task {
            do {
              chats = try await Orca.chats(path)
              binding = item
            } catch { editor.error = errorMessage(error) }
          }
        }
      }
      Divider()
      Button("Архивировать", systemImage: "archivebox") {
        editor.updateSession(item) { $0.archived = "Вручную" }
      }
    }
  }
  private func activate(_ item: LibrarySession) {
    guard editing == nil else { return }
    if editor.library?.id == item.id {
      collapsed.toggle()
    } else if editor.canReplace() {
      editor.attempt { try editor.enter(item) }
    }
  }

  private func rename(_ item: LibrarySession) {
    guard !archived else { return }
    editing = item.id
    name = item.name
  }
}
