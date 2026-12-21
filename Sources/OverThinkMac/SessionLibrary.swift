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
  var body: some View {
    VStack(spacing: 12) {
      if editor.project != nil {
        Button {
          editor.browsing = false
        } label: {
          Label("К диаграммам", systemImage: "chevron.left").frame(
            maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.borderless)
      }
      Picker("", selection: $archived) {
        Text("Активные").tag(false)
        Text("Архив").tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      TextField("Поиск сессий", text: $search).textFieldStyle(.roundedBorder)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 6) {
          ForEach(
            editor.sessions.filter {
              ($0.archived != nil) == archived
                && (search.isEmpty
                  || ($0.name + " " + ($0.worktree ?? "")).localizedCaseInsensitiveContains(search))
            }
          ) { item in row(item) }
        }
      }
      if !archived {
        if editor.project != nil {
          Button("Новая сессия", systemImage: "plus") { editor.newSession() }
        }
        Button("Импортировать в сессию…", systemImage: "square.and.arrow.down") {
          editor.choose(importing: true)
        }
      }
    }.padding(12).confirmationDialog(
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
    let subtitle =
      item.worktree.map {
        URL(fileURLWithPath: $0).pathComponents.suffix(2).joined(separator: " / ")
      } ?? "Без привязки"
    return HStack {
      VStack(alignment: .leading, spacing: 3) {
        if editing == item.id {
          TextField("Название", text: $name).onSubmit {
            editor.updateSession(item) { $0.name = name }
            editing = nil
          }.onExitCommand { editing = nil }
        } else {
          Text(item.name).fontWeight(.medium).lineLimit(1)
        }
        Text(item.archived ?? subtitle).font(.caption).opacity(0.8).lineLimit(1).help(
          item.worktree ?? subtitle)
      }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(
        count: 2
      ) { rename(item) }.onTapGesture {
        if selected {
          editor.browsing = false
        } else if editing == nil && editor.canReplace() {
          editor.attempt { try editor.enter(item) }
        }
      }
      Button {
        editor.updateSession(item) { value in
          if archived {
            value.archived = nil
            if value.removed { try value.bind(nil) }
          } else {
            value.archived = "Вручную"
          }
        }
      } label: {
        Image(systemName: archived ? "arrow.uturn.backward" : "archivebox")
      }.buttonStyle(.plain).help(archived ? "Восстановить" : "Архивировать")
    }.padding(9).foregroundStyle(selected && editing != item.id ? Color.white : Color.primary)
      .background(selected ? Brand.violet : Color.clear, in: RoundedRectangle(cornerRadius: 7))
      .contextMenu {
        if !archived {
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
        }
      }
  }
  private func rename(_ item: LibrarySession) {
    guard !archived else { return }
    editing = item.id
    name = item.name
  }
}
