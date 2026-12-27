import OverThinkCore
import SwiftUI

struct Workspace: View {
  @Bindable var editor: Editor
  @AppStorage("theme") private var theme = Theme.system
  @Environment(\.colorScheme) var scheme
  @Environment(\.undoManager) var undo
  @AppStorage("showArrowBar") var showArrowBar = true
  @AppStorage("workspaceSidebarWidth") private var sidebarWidth = 242.0
  @State private var draggingWidth: CGFloat?
  @AppStorage("splitInspector") private var splitInspector = false
  @State private var temporarilyExpanded = false
  private var inspectorExpansion: Binding<Bool> {
    Binding(
      get: { !splitInspector || temporarilyExpanded },
      set: { value in
        if splitInspector { temporarilyExpanded = value } else { hideInspector = !value }
      })
  }
  @State private var hideInspector = false
  @AppStorage("character") private var character = "off"
  let reviewCanvas: Editor
  private var canvas: Editor { editor.reviewing ? reviewCanvas : editor }
  @State private var measuredCanvas = false
  @State private var previousColumns: NavigationSplitViewVisibility?
  @State private var width: CGFloat = 0
  @State private var columns: NavigationSplitViewVisibility = .all

  private func finishRename(_ id: UUID) {
    guard editor.renaming == id else { return }
    editor.renaming = nil
    guard editor.inlineName != editor.selectedName else { return }
    editor.edit { try $0.renamed(id, to: editor.inlineName) }
  }

  private var layout: some View {
    HStack(spacing: 0) {
      if columns != .detailOnly {
        VStack(spacing: 0) {
          if editor.reviewing {
            ScrollView { DiagramBrowser(editor: reviewCanvas) }.padding(9)
          } else if editor.project == nil {
            SessionLibrary(editor: editor)
          } else {
            ProjectSidebar(
              editor: editor, expanded: inspectorExpansion, hideInspector: hideInspector)
          }
        }
        .frame(width: sidebarWidth).frame(maxHeight: .infinity).background(Brand.paper)
        Rectangle().fill(Brand.line).frame(width: 1)
          .overlay {
            Color.clear.frame(width: 8).contentShape(Rectangle())
              .onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
              .gesture(
                DragGesture(coordinateSpace: .global).onChanged { drag in
                  if draggingWidth == nil { draggingWidth = sidebarWidth }
                  sidebarWidth = min(
                    440, max(225, (draggingWidth ?? sidebarWidth) + drag.translation.width))
                }.onEnded { _ in draggingWidth = nil })
          }.zIndex(1)
      }
      Group {
        if editor.showProposals, let library = editor.library {
          SessionReview(
            editor: editor, discussion: editor.discussion, item: library, canvas: reviewCanvas
          ).id(library.id)
        } else if editor.diagram == nil {
          Welcome(editor: editor)
        } else {
          SectionCanvas(
            editor: editor, growth: editor.sectionEdit?.growth ?? 0
          )
          .background { Atmosphere() }.background { CanvasGrid(editor: editor) }.background(
            Brand.canvas
          )
          .overlay(alignment: .topLeading) {
            if editor.captionEdit == nil, !editor.readOnly,
              let id = editor.selectedConnection,
              let view = editor.diagram, view.type != .sequence,
              let points = editor.preview?.connectionPoints(id), !points.isEmpty
            {
              let a = points[(points.count - 1) / 2]
              let b = points[points.count / 2]
              let p = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
              if let project = editor.project,
                let edge = MenuEdge(id, project: project, diagram: view)
              {
                ArrowMenu(editor: editor, diagram: view, edge: edge, anchor: p).id(id)
              }
            }
          }
          .overlay(alignment: .topLeading) {
            if let draft = editor.noteEdit,
              let rect = editor.preview?.noteFrames[draft.id]
                ?? editor.preview?.messageFrames[draft.id]
            {
              NoteOverlay(editor: editor, draft: draft, rect: rect).id(draft.id)
            } else if let draft = editor.captionEdit, !editor.readOnly {
              let x = draft.center.x * editor.zoom + editor.offset.width
              let y = draft.center.y * editor.zoom + editor.offset.height
              InlineNameField(
                title: localized("Label"),
                text: Binding(
                  get: { editor.captionEdit?.text ?? "" },
                  set: { editor.captionEdit?.text = $0 }),
                commit: { editor.finishCaption(draft.id) }, cancel: { editor.captionEdit = nil }
              )
              .id(draft.id)
              .frame(width: 200)
              .offset(
                x: max(0, min(editor.viewport.width - 202, x - 100)),
                y: max(0, min(editor.viewport.height - 32, y - 12)))
            } else if let creation = editor.creation {
              CreationOverlay(editor: editor, creation: creation)
            }
          }

          .overlay(alignment: .topLeading) {
            if let id = editor.renaming,
              let rect = editor.preview?.frames[id]
                ?? editor.diagram?.containers?.first(where: { $0.id == id })?.rect
            {
              let scale = editor.zoom
              let origin = CGPoint(x: editor.offset.width, y: editor.offset.height)
              let input =
                editor.preview?.classTitleFrame(id).map {
                  CreationOverlay.classField(
                    frame: rect, origin: origin, scale: scale, viewport: editor.viewport, title: $0)
                }
                ?? CGRect(
                  x: rect.minX * scale + origin.x, y: rect.minY * scale + origin.y + 8,
                  width: max(140, rect.width * scale), height: 26)
              InlineNameField(
                title: localized("Name"), text: $editor.inlineName, commit: { finishRename(id) },
                cancel: { editor.renaming = nil }
              )
              .frame(width: input.width).offset(x: input.minX, y: input.minY)
            }
          }
          .onChange(of: editor.selection) {
            if editor.selection != editor.renaming { editor.renaming = nil }
          }
          .overlay(alignment: .bottom) {
            if let link = editor.quickLink, let bar = link.activation, !editor.readOnly {
              ActivationActions(editor: editor, bar: bar, link: link).padding(.bottom, 62)
            } else if showArrowBar, !editor.readOnly, editor.captionEdit == nil,
              let view = editor.diagram, view.type == .sequence, let id = editor.selectedConnection,
              let appearance = view.appearance(id), editor.preview?.connectionPoints(id) != nil
            {
              ArrowBar(editor: editor, id: id, diagram: view, value: appearance).id(id).padding(
                .bottom, 62)
            }
          }
          .overlay(alignment: .top) {
            if editor.quickLink?.activation == nil,
              editor.placement != nil || editor.connectionTool != nil, !editor.readOnly
            {
              HStack {
                if let kind = editor.connectionTool {
                  if editor.quickLink == nil || editor.diagram?.type != .useCase {
                    Text(localized(kind))
                  }
                  Text(editor.connectionPrompt)
                } else {
                  Text(localized("Click the canvas to place the element"))
                }
                Button(localized("Cancel")) { editor.connectionTool = nil }.keyboardShortcut(
                  .cancelAction)
              }.padding(8).background(.regularMaterial, in: Capsule()).padding(.top, 62)
            }
          }
          .onGeometryChange(for: CGSize.self) {
            $0.size
          } action: { size in
            editor.viewport = size
            // Only the first measurement replaces the provisional size used on open.
            // Resizing the window or sidebar must preserve the user's pan and zoom.
            // AppKit proposes a tiny nonzero size before the split view lays out its columns.
            if !measuredCanvas, size.width >= 300, size.height >= 240 {
              measuredCanvas = true
              if !editor.restoredViewport { editor.fit() }
            }
          }
          .onDisappear { measuredCanvas = false }
          .overlay {
            if hideInspector || columns == .detailOnly
              || !Inspector(editor: editor, expanded: inspectorExpansion).hasContent
            {
              switch character {
              case "alina": Companion<AlinaPose>(editor: editor)
              case "litovkin": Companion<LitovkinPose>(editor: editor)
              default: EmptyView()
              }
            }
          }
          .modifier(ToolInset(editor: editor))
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private var workspace: some View {
    @Bindable var active = canvas
    return
      VStack(spacing: 0) {
        WorkspaceHeader(
          editor: editor, active: active, columns: $columns, expanded: inspectorExpansion,
          hideInspector: $hideInspector, sidebarWidth: sidebarWidth)
        Rectangle().fill(Brand.line).frame(height: 1)
        layout
        if editor.diagram != nil && !editor.reviewing {
          Rectangle().fill(Brand.line).frame(height: 1)
          WorkspaceStatusBar(editor: editor)
        }
      }.ignoresSafeArea(.container, edges: .top).background(Brand.paper)
      .onChange(of: theme.palette(scheme), initial: true) {
        editor.canvasPalette = theme.palette(scheme)
        editor.rebuild()
      }
      .frame(minWidth: 820, minHeight: 500)
      .navigationTitle(
        [
          editor.library?.name ?? editor.file?.url.lastPathComponent ?? editor.project?.name
            ?? "OverThink", active.diagram?.name,
        ].compactMap { $0 }.joined(separator: " / ")
      )
  }

  var body: some View {
    workspace
      .onAppear {
        editor.undoManager = undo
        editor.refreshLibrary()
        columns = .all
      }
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        width = $0
      }
      .onChange(of: editor.reviewing) {
        if editor.reviewing && width - sidebarWidth < 900 {
          previousColumns = columns
          columns = .detailOnly
        } else if !editor.reviewing, let previousColumns {
          columns = previousColumns
          self.previousColumns = nil
        }
      }
      .onChange(of: Inspector(editor: editor, expanded: inspectorExpansion).target?.id) {
        hideInspector = false
        temporarilyExpanded = false
      }
      .onChange(of: editor.editingStyle) { hideInspector = false }
      .onChange(of: splitInspector) {
        temporarilyExpanded = false
        hideInspector = false
      }
      .onChange(of: editor.project != nil) { columns = .all }
      .sheet(
        isPresented: Binding(
          get: { editor.library == nil && editor.showProposals },
          set: { if editor.library == nil { editor.showProposals = $0 } })
      ) {
        ProposalsPanel(editor: editor)
      }
      .onChange(of: editor.editingDiagram) {
        if editor.editingDiagram == .choose { columns = .all }
      }
      .sheet(item: $editor.properties) { target in
        if let project = editor.project,
          let i = project.diagrams.firstIndex(where: { $0.id == editor.current })
        {
          Properties(editor: editor, project: project, index: i, target: target)
        }
      }
      .onChange(of: editor.current) {
        if !editor.restoredViewport { editor.fit() }
      }
      .onChange(of: editor.readOnly) { if editor.readOnly { editor.connectionTool = nil } }
      .sheet(isPresented: $editor.palette) {
        Palette(editor: editor, canvas: canvas)
      }
      .sheet(
        isPresented: Binding(
          get: { editor.action != nil }, set: { if !$0 { editor.action = nil } }),
        onDismiss: {
          editor.pending = nil
          editor.pendingKind = nil
          editor.noteAnchor = nil
          editor.linkTarget = nil
        }
      ) {
        EditForm(editor: editor)
      }
      .alert(
        "OverThink",
        isPresented: Binding(get: { editor.error != nil }, set: { if !$0 { editor.error = nil } })
      ) {
        Button("OK") { editor.error = nil }
      } message: {
        Text(editor.error ?? "")
      }
  }
}

struct EditForm: View {
  let editor: Editor
  @State private var text = ""
  @State private var kind: String
  @State private var target: UUID?
  @State private var operation: UUID?
  @State private var failure: String?
  @State private var destination: EventDestination = .end
  @FocusState private var focused: Bool
  let kinds: [String]
  private var targets: [(id: UUID, name: String)] {
    guard let source = editor.selection,
      editor.diagram?.type == .activity || editor.diagram?.type == .useCase
    else {
      return editor.elements
    }
    return editor.elements.filter { editor.targetKind(from: source, to: $0.id) != nil }
  }

  init(editor: Editor) {
    self.editor = editor
    let list: [String]
    switch editor.action {
    case "Element": list = editor.elementKinds
    case "Connect": list = editor.diagram?.type == .sequence ? editor.connectionKinds : []
    default: list = []
    }
    kinds = list
    _kind = State(
      initialValue: editor.pendingKind.flatMap { list.contains($0) ? $0 : nil } ?? list.first ?? "")
    _target = State(
      initialValue: editor.action == "Note"
        ? editor.noteAnchor
        : (editor.linkTarget ?? editor.elements.first(where: { $0.id != editor.selection })?.id
          ?? editor.selection))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(localized(editor.action ?? "")).font(.title2.bold())
      if !kinds.isEmpty {
        Picker(localized("Kind"), selection: $kind) {
          ForEach(kinds, id: \.self) {
            Text(localized($0))
              .tag($0)
          }
        }
      }
      if editor.action == "Connect" {
        Text(localized("From") + " · " + editor.selectedName)
        if kind != "self" {
          Picker(localized("To"), selection: $target) {
            ForEach(targets, id: \.id) { Text($0.name).tag(Optional($0.id)) }
          }
        }
        if let sequence = editor.diagram?.sequence, let project = editor.project,
          !["activate", "deactivate", "note"].contains(kind)
        {
          OperationPicker(
            sequence: sequence, classes: project.document.model.classes,
            receiver: kind == "self" ? editor.selection : target, operation: $operation)
        }
      }
      if editor.action == "Note" {
        Picker(localized("Attach to"), selection: $target) {
          Text(localized("Floating")).tag(UUID?.none)
          ForEach(editor.elements, id: \.id) { Text($0.name).tag(Optional($0.id)) }
        }
      }
      if let project = editor.project, let diagram = editor.diagram, diagram.type == .sequence,
        editor.action == "Connect" || editor.action == "Move Event"
      {
        PlacementPicker(
          project: project, diagram: diagram, destination: $destination,
          excluding: editor.action == "Move Event" ? editor.event : nil)
      }
      if editor.action == "Members" {
        Text(localized("One signature per line, for example +find(id: UUID): User")).font(.caption)
        TextEditor(text: $text).font(.body.monospaced()).frame(height: 130).focused($focused)
      } else if editor.action != "Move Event"
        && (editor.action != "Connect" || editor.diagram?.type == .sequence)
      {
        TextField(
          localized(
            editor.action == "Connect"
              ? "Message" : (editor.action == "Note" || editor.action == "Guard" ? "Text" : "Name")),
          text: $text
        ).focused($focused)
      }
      if let failure { Text(failure).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button(localized("Cancel")) { editor.action = nil }.keyboardShortcut(.cancelAction)
        Button(localized("Apply")) { submit() }.keyboardShortcut(.defaultAction)
          .disabled(editor.action == "Connect" && target == nil)
      }
    }.padding(24).frame(width: 420).onAppear {
      if editor.action == "Rename" { text = editor.selectedName }
      target =
        editor.linkTarget ?? editor.elements.first(where: { $0.id != editor.selection })?.id
        ?? editor.selection
      if editor.action == "Note" { target = editor.noteAnchor }
      if editor.action == "Connect", !targets.contains(where: { $0.id == target }) {
        target = targets.first?.id
      }
      focused = true
    }.onChange(of: kind) { operation = nil }
  }
  func submit() {
    guard let project = editor.project else { return }
    do {
      if let diagram = editor.current {
        if editor.action == "Move Event", let id = editor.event {
          try editor.apply(project.movingEvent(id, in: diagram, to: destination))
        } else if editor.action == "Guard", let id = editor.event {
          try editor.apply(project.changingEvent(id, in: diagram, .wrap(editor.fragment, text)))
        } else if editor.action == "Note" {
          try editor.apply(
            project.addingNote(
              text, in: diagram, at: target == nil ? editor.pending : nil, anchor: target))
          if editor.pending == nil || target != nil { editor.fit() }
        } else if editor.action == "Element" {
          try editor.apply(project.adding(text, kind: kind, in: diagram, at: editor.pending))
          editor.selection =
            ["system", "package", "swimlane"].contains(kind)
            ? editor.diagram?.containers?.last?.id : editor.elements.last?.id
          if editor.pending != nil, let id = editor.selection {
            editor.reveal(id)
          } else {
            editor.fit()
          }
        } else if let id = editor.selection {
          switch editor.action {
          case "Members": try editor.apply(project.addingMembers(text, to: id))
          case "Rename": try editor.apply(project.renamed(id, to: text))
          case "Connect":
            if let target {
              try editor.connect(
                project, from: id, to: target,
                kind: editor.targetKind(from: id, to: target) ?? kind,
                diagram: diagram, label: text,
                destination: destination, operation: operation)
            }
          default: break
          }
        }
      }
      editor.action = nil
    } catch { failure = errorMessage(error) }
  }
}

struct Palette: View {
  let editor: Editor
  let canvas: Editor
  @State var query = ""
  @FocusState var focused: Bool
  var commands: [String] {
    var commands = ["Open Project", "New Project", "Новая сессия"]
    if editor.project != nil {
      commands += ["Close Project", "Zoom to Fit", "Export PNG", "Export SVG"]
      if !editor.readOnly {
        if editor.library == nil && editor.canSave { commands.append("Save") }
        commands.append("Add Diagram")
        if editor.diagram != nil {
          commands += ["Add Element", "Add Note", "Arrange Diagram"]
        }
        if editor.selection != nil { commands += ["Rename", "Connect", "Duplicate"] }
      }
    }
    return commands.filter {
      query.isEmpty || localized($0).localizedCaseInsensitiveContains(query)
        || $0.localizedCaseInsensitiveContains(query)
    }
  }
  var body: some View {
    VStack(alignment: .leading) {
      TextField(localized("Find a command"), text: $query).focused($focused)
        .onSubmit { if let first = commands.first { run(first) } }
      Divider()
      ForEach(commands, id: \.self) { command in
        Button(localized(command)) { run(command) }.buttonStyle(.plain).padding(3)
      }
      Button(localized("Cancel")) { editor.palette = false }.keyboardShortcut(.cancelAction)
    }.padding(20).frame(width: 370).onAppear { focused = true }
  }
  func run(_ command: String) {
    editor.palette = false
    Task { @MainActor in
      await Task.yield()
      switch command {
      case "New Project": editor.newProject()
      case "Новая сессия": editor.newSession()
      case "Open Project": editor.choose()
      case "Close Project": editor.closeProject()
      case "Save": editor.save()
      case "Zoom to Fit": canvas.fit()
      case "Add Diagram": editor.chooseDiagramKind()
      case "Add Element": editor.addElement()
      case "Arrange Diagram":
        editor.layout()
      case "Duplicate": editor.duplicate()
      case "Export PNG": canvas.export("png")
      case "Export SVG": canvas.export("svg")
      default: editor.action = command.replacingOccurrences(of: "Add ", with: "")
      }
    }
  }
}
