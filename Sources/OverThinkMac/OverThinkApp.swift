import OverThinkCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct OverThinkApp: App {
  @FocusedValue(\.inSettings) private var inSettings
  @AppStorage("showCanvasGrid") private var showCanvasGrid = true
  @AppStorage("theme") var theme = Theme.system
  @AppStorage("autosave") var autosave = true
  @State private var editor: Editor
  @State private var reviewCanvas = Editor()
  private var canvas: Editor { editor.reviewing ? reviewCanvas : editor }
  init() {
    let model = Editor()
    _editor = State(initialValue: model)
    SessionServer.shared.start(model)
    if CommandLine.arguments.count == 2, CommandLine.arguments[1].hasSuffix(".ot") {
      model.open(URL(fileURLWithPath: CommandLine.arguments[1]))
    }
  }
  @NSApplicationDelegateAdaptor(Termination.self) private var termination
  var body: some Scene {
    Window("OverThink", id: "project") {
      Workspace(editor: editor, reviewCanvas: reviewCanvas)
        .dismissalConfirmationDialog(
          localized("Save changes before closing the project?"), shouldPresent: editor.dirty
        ) {
          Button(localized("Save")) {
            editor.save()
            if !editor.dirty { NSApp.terminate(nil) }
          }
          Button(localized("Cancel"), role: .cancel) {}
          Button(localized("Discard"), role: .destructive) {
            editor.discardProject()
            NSApp.terminate(nil)
          }
        }
        .onChange(of: autosave, initial: true) { editor.autosave = autosave }
        .preferredColorScheme(theme.scheme)
        // Native pop-up buttons also resolve their labels against the app appearance.
        .onChange(of: theme, initial: true) {
          Brand.current.theme = theme
          switch theme {
          case .system: NSApp.appearance = nil
          case .dark, .starStruck, .blood: NSApp.appearance = NSAppearance(named: .darkAqua)
          case .light, .icedOut: NSApp.appearance = NSAppearance(named: .aqua)
          }
        }
        .tint(Brand.violet)
        .onOpenURL { url in
          if url.isFileURL { editor.open(url) } else { editor.openSessionLink(url) }
        }
        .onAppear {
          termination.editor = editor
          NSApplication.shared.setActivationPolicy(.regular)
          NSApplication.shared.activate(ignoringOtherApps: true)
        }
        .task {
          while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(1)) } catch { break }
            editor.refreshLibrary()
            editor.refresh()
          }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1024, height: 680)
    .commands {
      CommandGroup(after: .toolbar) {
        Toggle("Точечная сетка", isOn: $showCanvasGrid)
      }
      CommandMenu(localized("Diagram")) {
        Button(localized("Next Diagram")) { canvas.cycleDiagram(1) }.keyboardShortcut(
          "]", modifiers: [.command, .shift])
        Button(localized("Previous Diagram")) { canvas.cycleDiagram(-1) }.keyboardShortcut(
          "[", modifiers: [.command, .shift])
        Button(localized("Select Next Element")) { canvas.cycleElement(1) }.keyboardShortcut(
          "]", modifiers: .command)
        Button(localized("Select Previous Element")) { canvas.cycleElement(-1) }.keyboardShortcut(
          "[", modifiers: .command)
        Divider()
        Button(localized("Add Element…")) { editor.addElement() }
          .keyboardShortcut("k").disabled(
            inSettings == true || editor.diagram == nil || editor.readOnly)
        Button(localized("Arrange Diagram")) { editor.layout() }
          .disabled(inSettings == true || editor.diagram == nil || editor.readOnly)
        if editor.diagram?.type == .class {
          Button(localized("Group by package")) { editor.layout(groupByPackage: true) }
            .disabled(inSettings == true || editor.readOnly)
        }
        Divider()
        Button(localized("Diagram Properties…")) { editor.properties = .diagram }.keyboardShortcut(
          "i", modifiers: [.command, .shift]
        ).disabled(editor.current == nil || editor.readOnly)
        Button(localized("Element Properties…")) {
          if let id = editor.selection { editor.properties = .element(id) }
        }.keyboardShortcut("i").disabled(editor.selection == nil || editor.readOnly)
        Button(localized("Connect…")) { editor.action = "Connect" }.keyboardShortcut("l").disabled(
          editor.selection == nil || editor.readOnly)
        Button(localized("Add Members…")) { editor.action = "Members" }.keyboardShortcut(
          "m", modifiers: [.command, .shift]
        ).disabled(editor.diagram?.type != .class || editor.selection == nil || editor.readOnly)
        Button(localized("Zoom to Fit")) { canvas.fit() }.keyboardShortcut("0")
      }
      CommandGroup(replacing: .newItem) {
        Button("Новая сессия") { editor.newSession() }.keyboardShortcut("n")
        Button(localized("Open…")) { editor.choose() }.keyboardShortcut("o")
        Button("Импортировать в сессию…") { editor.choose(importing: true) }
        Button(localized("Command Palette…")) { editor.palette = true }.keyboardShortcut(
          "p", modifiers: [.command, .shift])
      }
      CommandGroup(replacing: .saveItem) {
        if inSettings == true {
          Button(localized("Close Window")) { NSApp.keyWindow?.performClose(nil) }
            .keyboardShortcut("w")
        } else {
          Button(localized("Close Project")) { editor.closeProject() }
            .keyboardShortcut("w").disabled(editor.project == nil)
        }
        Divider()
        if editor.library == nil {
          Button(localized("Save")) { editor.save() }.keyboardShortcut("s").disabled(
            !editor.canSave)
          Button(localized("Save a Copy…")) { editor.save(copy: true) }.keyboardShortcut(
            "s", modifiers: [.command, .shift])
          Button(localized("Revert to Saved")) { editor.revert() }
        } else {
          Button("Экспорт .ot…") { editor.save(copy: true) }
        }
        Button(localized("Export")) { canvas.showExportOptions.toggle() }
          .keyboardShortcut("e").disabled(canvas.preview == nil)
        Button(localized("Copy PNG")) { canvas.export("png", copy: true) }
          .keyboardShortcut("c", modifiers: [.command, .shift]).disabled(canvas.preview == nil)
        Button(localized("Restore Opening State")) { editor.restoreOpeningState() }
          .disabled(!editor.canRestoreOpeningState)
        Button(localized("Recover Draft…")) { editor.recover() }
      }
    }
    Settings { EditorSettings() }
  }
}

@MainActor @Observable
final class Editor {
  var library: LibrarySession?
  var sessions = [LibrarySession]()
  var discussion = Discussion()
  var restoredViewport = false
  var showProposals = false {
    didSet {
      if oldValue && !showProposals && library != nil { restoredViewport = true }
    }
  }
  var proposals = [PendingProposal]()
  var hasPendingProposals: Bool { !proposals.isEmpty }
  var agentMode = AgentMode.review
  var welcomeQuote = WelcomeQuote.next()
  var project: Project?
  var current: UUID? {
    didSet {
      if current != oldValue {
        restoredViewport = false
        sectionEdit = nil
        creation = nil
        selection = nil
        connectionTool = nil
        rebuild()
      }
    }
  }
  var lineStyles = false
  var stylesTab = false { didSet { if !stylesTab { editingStyle = nil } } }
  var editingStyle: String?
  var recentColors: [String] = []
  var metadata = false
  private(set) var group = Set<UUID>()
  var selectedObjects: Set<UUID> {
    if let id = selection ?? selectedNote { return [id] }
    return group
  }

  func selectObjects(_ ids: Set<UUID>) {
    selection = nil
    if ids.count > 1 {
      group = ids
    } else if let id = ids.first {
      if preview?.noteFrames[id] != nil { selectedNote = id } else { selection = id }
    }
  }

  var selection: UUID? {
    didSet {
      group = []
      editingStyle = nil
      selectedConnection = nil
      selectedNote = nil
      noteEdit = nil
    }
  }
  var selectedConnection: UUID? {
    didSet { if selectedConnection != captionEdit?.id { captionEdit = nil } }
  }
  var captionEdit: CaptionEdit?
  var editingDiagram: DiagramEdit?
  var canvasPalette: OverThinkCore.Preview.Palette = .editor
  var noteEdit: NoteEdit?
  var sectionEdit: SectionEdit?
  var creation: Creation?
  var selectedNote: UUID?
  var renaming: UUID?
  var inlineName = ""
  var palette = false
  var routePreview: OverThinkCore.Preview?
  var preview: OverThinkCore.Preview? { didSet { routePreview = nil } }
  var file: ProjectFile?
  // Undo can cross a save in both directions. Keep the saved revision independent of Undo.
  private(set) var revision = UUID()
  private var savedRevision: UUID?
  private var opening: (project: Project, revision: UUID)?
  var canRestoreOpeningState: Bool {
    !readOnly && opening != nil && opening?.revision != revision
  }
  var autosave = true {
    didSet { scheduleAutosave() }
  }
  @ObservationIgnored private(set) var pendingSave: Task<Void, Never>?

  private func scheduleAutosave() {
    pendingSave?.cancel()
    pendingSave = nil
    guard library == nil, autosave, file != nil, dirty, !readOnly else { return }
    pendingSave = Task { [weak self] in
      do {
        try await Task.sleep(for: .seconds(2))
        // Let the user decide first if a close or discard prompt is open.
        while NSApp?.modalWindow != nil || NSApp?.mainWindow?.attachedSheet != nil {
          try await Task.sleep(for: .milliseconds(200))
        }
      } catch { return }
      guard !Task.isCancelled else { return }
      self?.save()
    }
  }

  func restoreOpeningState() {
    guard canRestoreOpeningState, let opening else { return }
    attempt {
      try apply(opening.project, restoring: opening.revision)
      undoManager?.setActionName(localized("Restore Opening State"))
    }
  }

  var canSave: Bool { project != nil && !readOnly && (file == nil || dirty) }
  var dirty: Bool { project != nil && revision != savedRevision }
  var locked = false
  var error: String?
  var zoom = 1.0
  var exportScale = 2.0
  var exportMargin = 32.0
  var transparent = false
  var showExportOptions = false
  var viewport = CGSize(width: 650, height: 600)
  let recovery = URL.applicationSupportDirectory.appending(path: "OverThink/Drafts")
  var draft: RecoveryDraft?
  var abandonedOwner: String?
  var offset = CGSize(width: 60, height: 72)
  var placement: String?
  func addElement() {
    connectionTool = nil
    action = "Element"
  }
  var quickLink: QuickLink?
  var markerAnchor: OverThinkCore.Anchor?
  var connectionTool: String? {
    didSet {
      quickLink = nil
      markerAnchor = nil
      connectionSource = nil
      placement = nil
    }
  }
  var connectionSource: UUID?
  var connectionPrompt: String {
    if diagram?.type == .useCase || diagram?.type == .activity {
      return localized(connectionSource == nil ? "Select source" : "Select target")
    }
    if diagram?.type == .class {
      return localized(connectionSource == nil ? "Select source class" : "Select target class")
    }
    return localized(connectionSource == nil ? "Select sender" : "Select receiver")
  }
  var pendingKind: String?
  var noteAnchor: UUID?
  var pending: CGPoint?
  var event: UUID?
  var fragment = "opt"
  func duplicate() {
    guard let selection, let current else { return }
    edit { try $0.duplicated(selection, in: current) }
    self.selection = elements.last?.id
    fit()
  }
  var action: String?
  var properties: PropertyTarget?
  var linkTarget: UUID?
  var undoManager: UndoManager?
  var diagram: Diagram? { project?.diagrams.first { $0.id == current } }
  var elements: [(id: UUID, name: String)] {
    guard let project, let diagram else { return [] }
    return project.elements(in: diagram)
  }
  func cycleDiagram(_ step: Int) {
    guard let items = project?.diagrams, !items.isEmpty else { return }
    let i = items.firstIndex { $0.id == current } ?? 0
    current = items[(i + step + items.count) % items.count].id
  }
  func cycleElement(_ step: Int) {
    let items = elements
    guard !items.isEmpty else { return }
    let i = items.firstIndex { $0.id == selection } ?? (step == 1 ? -1 : 0)
    selection = items[(i + step + items.count) % items.count].id
  }
  var selectedName: String {
    diagram?.containers?.first(where: { $0.id == selection })?.name ?? elements.first {
      $0.id == selection
    }?.name ?? ""
  }
  var viewOnly = false
  var movingCards = false
  var keepPackage = false
  var reviewing: Bool { library != nil && showProposals }
  var writeProtected: Bool {
    viewOnly || locked || project?.unknownField != nil || library?.archived != nil
  }
  var readOnly: Bool { writeProtected || reviewing }
  func attempt(_ body: () throws -> Void) {
    do { try body() } catch { self.error = errorMessage(error) }
  }
  func rebuild() {
    preview = nil
    guard let diagram, let project else { return }
    attempt {
      preview = try OverThinkCore.Preview(
        project: project, diagram: diagram, palette: canvasPalette)
    }
  }
  func reset(_ value: Project?, file: ProjectFile?) {
    movingCards = false
    keepPackage = false
    pendingSave?.cancel()
    pendingSave = nil
    revision = UUID()
    opening = file == nil ? nil : value.map { ($0, revision) }
    clearDraft()
    connectionTool = nil
    stylesTab = false
    metadata = false
    if file == nil || self.file !== file || project?.document.id != value?.document.id {
      rememberViewport()
      library = LibrarySession.at(file?.url)
      discussion = Discussion()
      proposals.removeAll()
      showProposals = false
      restoredViewport = false
      agentMode = .review
    }
    self.file = file
    project = value
    selection = nil
    sectionEdit = nil
    renaming = nil
    editingDiagram = nil
    current = value?.diagrams.first?.id
    savedRevision = revision
    locked = file?.isLocked ?? false
    abandonedOwner = file?.abandonedOwner
    undoManager?.removeAllActions()
    rebuild()
    fit()
    if let library { attach(library) }
  }
  func layout(groupByPackage: Bool = false) {
    guard let current, !readOnly else { return }
    let id = current.uuidString
    edit { project in
      let value = try groupByPackage ? project.groupedByPackage(id) : project
      return try value.laidOut(id, mode: .automatic)
    }
    fit()
  }
  /// Pan just enough to expose the selected frame, keeping its model position intact.
  func reveal(_ id: UUID) {
    guard let frame = preview?.frames[id] ?? preview?.noteFrames[id] ?? preview?.containerFrames[id]
    else { return }
    // Reserve the same margins and bottom controls as fit().
    let width = max(100, viewport.width - 32)
    let height = max(100, viewport.height - 76)
    zoom = min(zoom, width / max(1, frame.width), height / max(1, frame.height))
    offset.width = max(16 - frame.minX * zoom, min(offset.width, 16 + width - frame.maxX * zoom))
    offset.height = max(16 - frame.minY * zoom, min(offset.height, 16 + height - frame.maxY * zoom))
  }
  func fit() {
    guard let b = preview?.contentBounds, !b.isNull else {
      zoom = 1
      offset = CGSize(width: 60, height: 72)
      return
    }
    let tool =
      ToolPosition(rawValue: UserDefaults.standard.string(forKey: "toolPosition") ?? "") ?? .top
    let inset: CGFloat = viewOnly || readOnly ? 0 : 48
    let left: CGFloat = tool == .left ? inset : 0
    let top: CGFloat = tool == .top ? inset : 0
    let width = max(100, viewport.width - 32 - (tool.vertical ? inset : 0))
    let height = max(100, viewport.height - 32 - (tool.vertical ? 0 : inset))
    zoom = min(1, width / max(1, b.width), height / max(1, b.height))
    offset = CGSize(
      width: 16 + left + (width - b.width * zoom) / 2 - b.minX * zoom,
      height: 16 + top + max(0, (height - b.height * zoom) / 2 - top * 2 / 3) - b.minY * zoom)
  }
  func canReplace() -> Bool {
    guard dirty else { return true }
    let alert = NSAlert()
    alert.messageText = localized("Discard unsaved changes?")
    alert.addButton(withTitle: localized("Cancel"))
    alert.addButton(withTitle: localized("Discard"))
    return alert.runModal() == .alertSecondButtonReturn
  }
  func confirmClose() -> Bool {
    guard dirty else { return true }
    let alert = NSAlert()
    alert.messageText = localized("Save changes before closing the project?")
    alert.addButton(withTitle: localized("Save"))
    alert.addButton(withTitle: localized("Cancel")).keyEquivalent = "\u{1b}"
    alert.addButton(withTitle: localized("Discard")).hasDestructiveAction = true
    switch alert.runModal() {
    case .alertFirstButtonReturn:
      save()
      return !dirty
    case .alertThirdButtonReturn: return true
    default: return false
    }
  }
  func closeProject() {
    guard project != nil, confirmClose() else { return }
    discardProject()
    welcomeQuote = WelcomeQuote.next(excluding: welcomeQuote)
  }
  func discardProject() {
    file?.cancel()
    reset(nil, file: nil)
  }

  func newProject() {
    guard canReplace() else { return }
    attempt { reset(try Project.empty().addingDiagram("Domain", kind: .class), file: nil) }
  }
  func newSession() {
    guard canReplace() else { return }
    attempt { try enter(LibrarySession.create()) }
  }
  func open(_ url: URL) {
    guard canReplace() else { return }
    attempt {
      let session = try ProjectFile(url)
      reset(session.project, file: session)
    }
  }
  func choose(importing: Bool = false) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "ot") ?? .json]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    if !importing {
      open(url)
    } else if canReplace() {
      attempt { try enter(LibrarySession.create(project: ProjectFile(url).project)) }
    }
  }
  func reclaim() {
    guard let file, let owner = abandonedOwner else { return }
    let prompt = NSAlert()
    prompt.messageText = localized("Remove the abandoned lock?")
    prompt.informativeText =
      localized("The local writer has exited. Confirm that no other editor is using this file.")
    prompt.addButton(withTitle: localized("Cancel"))
    prompt.addButton(withTitle: localized("Unlock"))
    if prompt.runModal() == .alertSecondButtonReturn {
      attempt {
        try file.releaseAbandonedLock(confirmedOwner: owner)
        refresh()
      }
    }
  }
  func refresh() {
    guard let file, !dirty, noteEdit == nil, sectionEdit == nil, action == nil, properties == nil,
      renaming == nil,
      editingDiagram == nil
    else { return }
    locked = file.isLocked
    abandonedOwner = locked ? file.abandonedOwner : nil
    do {
      if try file.reload() {
        // An external writer cannot share Undo snapshots, but the viewport is still valid.
        let id = current
        let selected = selectedObjects
        let connection = selectedConnection
        let previousZoom = zoom
        let previousOffset = offset
        reset(file.project, file: file)
        if let id, project?.diagrams.contains(where: { $0.id == id }) == true {
          current = id
          zoom = previousZoom
          offset = previousOffset
          selectObjects(
            selected.filter {
              preview?.frames[$0] != nil || preview?.noteFrames[$0] != nil
                || preview?.containerFrames[$0] != nil
            })
          if let connection,
            preview?.connectionPoints(connection) != nil
              || preview?.messageFrames[connection] != nil
          {
            selectedConnection = connection
          }
        }
      }
    } catch { if self.error == nil { self.error = errorMessage(error) } }
  }
  func removeConnection(_ id: UUID) {
    guard let diagram, preview?.connectionPoints(id) != nil else { return }
    edit { project in
      if diagram.type == .sequence {
        return try project.removingMessage(
          id, in: diagram.id, activations: self.preview?.activations ?? [])
      }
      return try project.removingRelation(id, in: diagram.id, everywhere: false)
    }
  }
  func removeFromDiagram(_ id: UUID) {
    guard let current, !readOnly else { return }
    connectionTool = nil
    edit { try $0.removingView(id, in: current) }
  }
  func apply(_ change: Project, restoring: UUID? = nil, alreadySaved: Bool = false) throws {
    guard !writeProtected, !reviewing || alreadySaved else {
      throw ProjectError(localized("Read only"))
    }
    let value: Project
    if restoring == nil, let project, let current {
      value = try change.arrangingChanges(from: project, in: current, mode: .hybrid)
    } else {
      value = change
    }
    if let file, !alreadySaved {
      if let library, try LibrarySession.load(library.id).archived != nil {
        throw ProjectError("Archived session")
      }
      try file.update { _ in value }
      if library != nil {
        do { try file.save() } catch {
          file.cancel()
          throw error
        }
      }
    }
    if let previous = project {
      let previousRevision = revision
      let previousSelection = selectedObjects
      let previousConnection = selectedConnection
      let previousDiagram = current
      undoManager?.registerUndo(withTarget: self) { editor in
        MainActor.assumeIsolated {
          editor.attempt {
            try editor.apply(previous, restoring: previousRevision)
            if editor.current == previousDiagram {
              editor.selectObjects(previousSelection)
              editor.selectedConnection = previousConnection
            }
          }
        }
      }
    }
    if quickLink != nil { connectionTool = nil }
    revision = restoring ?? UUID()
    if alreadySaved || library != nil { savedRevision = revision }
    project = value
    if let editingStyle, value.document.styles?[editingStyle] == nil { self.editingStyle = nil }
    scheduleAutosave()
    if !dirty {
      file?.cancel()
      clearDraft()
    } else {
      attempt {
        if let draft {
          try draft.save(value)
        } else {
          draft = try RecoveryDraft(directory: recovery, project: value)
        }
      }
    }
    if !value.diagrams.contains(where: { $0.id == current }) { current = value.diagrams.first?.id }
    if let selection, diagram?.containers?.contains(where: { $0.id == selection }) != true,
      !elements.contains(where: { $0.id == selection })
    {
      self.selection = nil
    }
    rebuild()
    if !group.isEmpty {
      selectObjects(group.filter { preview?.frames[$0] != nil || preview?.noteFrames[$0] != nil })
    }
    if let selectedConnection, preview?.connectionPoints(selectedConnection) == nil,
      preview?.messageFrames[selectedConnection] == nil
    {
      self.selectedConnection = nil
    }
  }
  func clearDraft() {
    try? draft?.discard()
    draft = nil
  }
  func recover() {
    guard canReplace() else { return }
    let panel = NSOpenPanel()
    panel.directoryURL = recovery
    panel.prompt = localized("Recover as Copy")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    attempt {
      let recovered = try RecoveryDraft.read(url)
      reset(recovered, file: nil)
      savedRevision = nil
    }
  }
  func edit(_ change: (Project) throws -> Project) {
    guard let project, !readOnly else { return }
    attempt { try apply(change(project)) }
  }
  func revert() {
    guard canReplace(), let file else { return }
    let baseline = opening
    file.cancel()
    reset(file.project, file: file)
    opening = baseline
    refresh()
  }
  private(set) var saveCount = 0
  func save(copy: Bool = false) {
    guard let project, copy || canSave else { return }
    attempt {
      if let file, !copy {
        try file.save()
      } else {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = project.name + (copy ? " Copy.ot" : ".ot")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.pathExtension.lowercased() == "ot" else {
          throw ProjectError(localized("Choose a filename ending in .ot"))
        }
        try project.encoded().write(to: url, options: .withoutOverwriting)
        if copy { return }
        let created = try ProjectFile(url)
        self.file = created
        opening = (project, revision)
      }
      pendingSave?.cancel()
      pendingSave = nil
      clearDraft()
      savedRevision = revision
      saveCount += 1
    }
  }
  func export(_ format: String, selected: Bool = false, all: Bool = false, copy: Bool = false) {
    guard let diagram, let project, !selected || selection != nil else { return }
    let target = selected ? selection : nil
    attempt {
      var url: URL?
      if !copy {
        let panel = NSSavePanel()
        panel.nameFieldStringValue =
          all ? "Diagrams" : (selected ? selectedName : diagram.name) + "." + format
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        url = destination
      }
      let warnings: [String]
      if all, let url {
        warnings = try project.exportAll(
          to: url, format: format, margin: exportMargin, scale: exportScale,
          transparent: transparent)
      } else {
        let result = try project.export(
          diagram, format: format, selection: target, margin: exportMargin,
          scale: exportScale, transparent: transparent)
        if let url {
          try result.data.write(to: url, options: .withoutOverwriting)
        } else {
          try copyExport(result.data, format: format, to: .general)
        }
        warnings = result.warnings
      }
      if !warnings.isEmpty { error = warnings.map(diagnostic).joined(separator: "\n") }
    }
  }
}

@MainActor final class Termination: NSObject, NSApplicationDelegate {
  weak var editor: Editor?
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let editor else { return .terminateNow }
    guard editor.confirmClose() else { return .terminateCancel }
    editor.rememberViewport()
    SessionServer.shared.stop()
    editor.file?.cancel()
    editor.clearDraft()
    return .terminateNow
  }
}
