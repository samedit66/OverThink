import OverThinkCore
import SwiftUI

// Keep the resize handle inside the detail area. A window-level inspector
// can intercept toolbar clicks on the same vertical line as its divider.
private struct InspectorSplit: ViewModifier {
  let editor: Editor
  let isPresented: Bool

  func body(content: Content) -> some View {
    HSplitView {
      content.frame(minWidth: 200, maxWidth: .infinity)
      if isPresented {
        Inspector(editor: editor)
          .frame(minWidth: 280, idealWidth: 312, maxWidth: 440)
      }
    }
  }
}

struct Workspace: View {
  @Bindable var editor: Editor
  @Environment(\.colorScheme) var scheme
  @Environment(\.undoManager) var undo
  @AppStorage("showArrowBar") var showArrowBar = true
  @State private var showInspector = false
  @State private var measuredCanvas = false
  @State private var columns: NavigationSplitViewVisibility = .detailOnly

  private func finishRename(_ id: UUID) {
    guard editor.renaming == id else { return }
    editor.renaming = nil
    guard editor.inlineName != editor.selectedName else { return }
    editor.edit { try $0.renamed(id, to: editor.inlineName) }
  }

  var body: some View {
    NavigationSplitView(columnVisibility: $columns) {
      VStack(spacing: 0) {
        Picker("", selection: $editor.stylesTab) {
          Text(localized("Diagrams")).tag(false)
          Text(localized("Styles")).tag(true)
        }.labelsHidden().pickerStyle(.segmented).padding(12)
        ScrollView {
          if editor.stylesTab {
            StyleLibrary(editor: editor)
          } else {
            LazyVStack(alignment: .leading, spacing: 4) {
              ForEach(editor.project?.diagrams ?? [], id: \.id) { diagram in
                DiagramRow(editor: editor, diagram: diagram)
              }
            }.padding(.horizontal, 12)
          }
        }
        if !editor.stylesTab {
          Button(localized("Add Diagram"), systemImage: "plus") { editor.action = "Diagram" }
            .disabled(editor.project == nil || editor.readOnly).padding()
        }
      }.navigationSplitViewColumnWidth(min: 190, ideal: 225)
        .onChange(of: editor.stylesTab) { if editor.stylesTab { columns = .all } }
    } detail: {
      if editor.diagram == nil {
        Welcome(editor: editor)
      } else {
        CanvasView(
          editor: editor, preview: editor.preview, selection: editor.selection,
          selectedConnection: editor.selectedConnection, zoom: editor.zoom,
          offset: editor.offset
        )
        .background(scheme == .dark ? Color(white: 0.11) : Color.white)
        .overlay(alignment: .topLeading) {
          if let draft = editor.sectionEdit {
            SectionOverlay(editor: editor, draft: draft).id(draft.id)
          }
        }
        .overlay(alignment: .topLeading) {
          if showArrowBar, editor.captionEdit == nil, !editor.readOnly,
            let id = editor.selectedConnection,
            let view = editor.diagram, let appearance = view.appearance(id),
            let points = editor.preview?.connectionPoints(id), !points.isEmpty
          {
            let a = points[(points.count - 1) / 2]
            let b = points[points.count / 2]
            let p = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            ArrowBar(editor: editor, id: id, diagram: view, value: appearance)
              .offset(
                x: max(
                  8, min(editor.viewport.width - 238, p.x * editor.zoom + editor.offset.width - 115)
                ),
                y: max(
                  8,
                  min(editor.viewport.height - 100, p.y * editor.zoom + editor.offset.height - 65)))
          }
        }
        .dropDestination(for: String.self) { values, p in
          guard let value = values.first, value.hasPrefix("overthink-tool:"), !editor.readOnly
          else { return false }
          editor.begin(
            String(value.dropFirst("overthink-tool:".count)),
            at: CGPoint(
              x: (p.x - editor.offset.width) / editor.zoom,
              y: (p.y - editor.offset.height) / editor.zoom))
          return true
        }
        .overlay(alignment: .topLeading) {
          if let draft = editor.captionEdit, !editor.readOnly {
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
            let x =
              creation.point.map { $0.x * editor.zoom + editor.offset.width } ?? editor.viewport
              .width / 2 - 90
            let y =
              creation.point.map { $0.y * editor.zoom + editor.offset.height } ?? editor.viewport
              .height / 2
            InlineNameField(
              title: localized(creation.kind), text: $editor.inlineName,
              commit: editor.finishCreation, cancel: { editor.creation = nil }
            )
            .frame(width: 180).offset(
              x: max(0, min(editor.viewport.width - 182, x)),
              y: max(0, min(editor.viewport.height - 35, y)))
          }
        }

        .overlay(alignment: .topLeading) {
          if let id = editor.renaming,
            let rect = editor.preview?.frames[id]
              ?? editor.diagram?.containers?.first(where: { $0.id == id })?.rect
          {
            InlineNameField(
              title: localized("Name"), text: $editor.inlineName,
              commit: { finishRename(id) }, cancel: { editor.renaming = nil }
            )
            .frame(width: max(140, rect.width * editor.zoom))
            .offset(
              x: rect.minX * editor.zoom + editor.offset.width,
              y: rect.minY * editor.zoom + editor.offset.height + 8
            )
          }
        }
        .onChange(of: editor.selection) {
          if editor.selection != editor.renaming { editor.renaming = nil }
        }
        .overlay(alignment: .top) {
          if editor.placement != nil || editor.connectionTool != nil, !editor.readOnly {
            HStack {
              if let kind = editor.connectionTool {
                Text(localized(kind))
                Text(editor.connectionPrompt)
              } else {
                Text(localized("Click the canvas to place the element"))
              }
              Button(localized("Cancel")) { editor.connectionTool = nil }.keyboardShortcut(
                .cancelAction)
            }.padding(8).background(.regularMaterial, in: Capsule()).padding(8)
          }
        }
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: { size in
          editor.viewport = size
          // Only the first measurement replaces the provisional size used on open.
          // Resizing the window or inspector must preserve the user's pan and zoom.
          if !measuredCanvas, size.width > 0, size.height > 0 {
            measuredCanvas = true
            editor.fit()
          }
        }
        .onDisappear { measuredCanvas = false }
        .safeAreaInset(edge: .bottom) {
          HStack {
            if editor.readOnly {
              Label(
                localized(
                  editor.locked
                    ? "Locked"
                    : (editor.project?.unknownField != nil ? "Unknown fields" : "View only")),
                systemImage: "lock")
            }
            if editor.abandonedOwner != nil { Button(localized("Unlock…")) { editor.reclaim() } }
            DiagramActions(editor: editor).fixedSize()
            if editor.dirty { Text(localized("Unsaved changes")) }
            Text(editor.preview?.warnings.first.map(diagnostic) ?? "").lineLimit(1)
            Spacer()
            Button("−") { editor.zoom = max(0.1, editor.zoom / 1.2) }
            Button("\(Int(editor.zoom*100))%") { editor.fit() }
            Button("+") { editor.zoom = min(5, editor.zoom * 1.2) }
          }.padding(10).background(.bar)
        }
        .modifier(ToolInset(editor: editor))
        .modifier(InspectorSplit(editor: editor, isPresented: showInspector))
        .task(id: Inspector(editor: editor).hasContent) {
          let visible = Inspector(editor: editor).hasContent
          if visible && !showInspector {
            // Keep the original hit target under the pointer until the gesture finishes.
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            while !Task.isCancelled && NSEvent.pressedMouseButtons != 0 {
              try? await Task.sleep(for: .milliseconds(50))
            }
          }
          if !Task.isCancelled { showInspector = visible }
        }
      }
    }
    .onChange(of: scheme, initial: true) {
      editor.canvasPalette = scheme == .dark ? .dark : .editor
      editor.rebuild()
    }
    .frame(minWidth: 820, minHeight: 500)
    .navigationTitle(editor.file?.url.lastPathComponent ?? editor.project?.name ?? "OverThink")
    .toolbar {
      if editor.project != nil {
        if let diagram = editor.diagram {
          ConnectionMenu(editor: editor, sequence: diagram.type == .sequence)
        }
        Button(localized("Close Project"), systemImage: "house") { editor.closeProject() }
          .help(localized("Close Project"))
        Button(localized("Open"), systemImage: "folder") { editor.choose() }
        Button(
          localized("Save"),
          systemImage: editor.saveConfirmation == nil ? "square.and.arrow.down" : "checkmark"
        ) { editor.save() }
        .disabled(!editor.canSave)
        .help(localized("Save") + " (⌘S)")
        Button(
          localized("Agent proposals"),
          systemImage: editor.hasPendingProposals
            ? "tray.full.fill" : "tray"
        ) { editor.showProposals = true }.disabled(editor.file == nil).help(
          localized("Agent proposals"))
        Button(localized("Add Element"), systemImage: "plus") { editor.addElement() }
          .keyboardShortcut("k")
          .disabled(editor.current == nil || editor.readOnly)
        Menu(localized("Layout"), systemImage: "rectangle.3.group") {
          Toggle(localized("Quick arrow bar"), isOn: $showArrowBar)
          Picker(localized("Mode"), selection: $editor.layoutMode) {
            Text(localized("Hybrid")).tag(Project.LayoutMode.hybrid)
            Text(localized("Automatic")).tag(Project.LayoutMode.automatic)
            Text(localized("Manual")).tag(Project.LayoutMode.manual)
          }
          Button(localized("Apply to Diagram")) { editor.layout() }.disabled(
            editor.layoutMode == .manual)
          if editor.diagram?.type == .class {
            Button(localized("Group by package")) {
              let id = editor.current?.uuidString
              editor.edit { try $0.groupedByPackage(id).laidOut(id, mode: .automatic) }
              editor.fit()
            }.disabled(editor.layoutMode == .manual)
          }
          Button(localized("Apply to Selection")) { editor.layout(selected: true) }.disabled(
            editor.selection == nil || editor.layoutMode == .manual)
        }.disabled(editor.current == nil || editor.readOnly)
        Menu(localized("Export"), systemImage: "square.and.arrow.up") {
          Button(localized("Image Options…")) { editor.showExportOptions = true }
          ForEach(["png", "svg", "pdf", "puml", "mmd"], id: \.self) { format in
            Button(format.uppercased()) { editor.export(format) }
          }
          Menu(localized("Selection")) {
            ForEach(["png", "svg", "pdf", "puml", "mmd"], id: \.self) { format in
              Button(format.uppercased()) { editor.export(format, selected: true) }
            }
          }.disabled(editor.selection == nil)
          Menu(localized("All Diagrams")) {
            ForEach(["png", "svg", "pdf", "puml", "mmd"], id: \.self) { format in
              Button(format.uppercased()) { editor.export(format, all: true) }
            }
          }
          Button(localized("Copy PNG")) {
            editor.attempt {
              guard let project = editor.project, let diagram = editor.diagram else { return }
              let data = try project.export(
                diagram, format: "png", margin: editor.exportMargin, scale: editor.exportScale,
                transparent: editor.transparent
              ).data
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setData(data, forType: .png)
            }
          }
        }.disabled(editor.preview == nil)
        Toggle(localized("View Only"), systemImage: "eye", isOn: $editor.viewOnly).disabled(
          editor.dirty)
      }
      SettingsLink {
        Label(localized("Settings…"), systemImage: "gearshape")
      }.help(localized("Settings…") + " (⌘,)")
    }
    .onAppear { editor.undoManager = undo }
    .onChange(of: editor.project != nil, initial: true) {
      columns = editor.project == nil ? .detailOnly : .all
    }
    .sheet(isPresented: $editor.showProposals) { ProposalsPanel(editor: editor) }
    .sheet(isPresented: $editor.showExportOptions) {
      Form {
        Picker(localized("PNG scale"), selection: $editor.exportScale) {
          ForEach([1.0, 2.0, 3.0, 4.0], id: \.self) { Text("\(Int($0))×").tag($0) }
        }
        Stepper(
          String(format: localized("Margin · %lld pt"), Int(editor.exportMargin)),
          value: $editor.exportMargin, in: 0...256,
          step: 4)
        Toggle(localized("Transparent background"), isOn: $editor.transparent)
        Button(localized("Done")) { editor.showExportOptions = false }.keyboardShortcut(
          .defaultAction)
      }.padding(24).frame(width: 380)
    }
    .sheet(item: $editor.properties) { target in
      if let project = editor.project,
        let i = project.diagrams.firstIndex(where: { $0.id == editor.current })
      {
        Properties(editor: editor, project: project, index: i, target: target)
      }
    }
    .onChange(of: editor.current) { editor.fit() }
    .onChange(of: editor.readOnly) { if editor.readOnly { editor.connectionTool = nil } }
    .sheet(isPresented: $editor.palette) { Palette(editor: editor) }
    .sheet(
      isPresented: Binding(get: { editor.action != nil }, set: { if !$0 { editor.action = nil } }),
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
  init(editor: Editor) {
    self.editor = editor
    let list: [String]
    switch editor.action {
    case "Diagram": list = ["class", "sequence", "useCase"]
    case "Element": list = editor.elementKinds
    case "Connect": list = editor.connectionKinds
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
            Text(localized(editor.action == "Diagram" && $0 == "useCase" ? "Use Case Diagram" : $0))
              .tag($0)
          }
        }
      }
      if editor.action == "Connect" {
        Text(localized("From") + " · " + editor.selectedName)
        if kind != "self" {
          Picker(localized("To"), selection: $target) {
            ForEach(editor.elements, id: \.id) { Text($0.name).tag(Optional($0.id)) }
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
      }
    }.padding(24).frame(width: 420).onAppear {
      if editor.action == "Rename" { text = editor.selectedName }
      target =
        editor.linkTarget ?? editor.elements.first(where: { $0.id != editor.selection })?.id
        ?? editor.selection
      if editor.action == "Note" { target = editor.noteAnchor }
      focused = true
    }.onChange(of: kind) { operation = nil }
  }
  func submit() {
    guard let project = editor.project else { return }
    do {
      if editor.action == "Diagram" {
        let next = try project.addingDiagram(text, kind: Diagram.Kind(rawValue: kind) ?? .class)
        try editor.apply(next)
        editor.current = next.diagrams.last?.id
      } else if let diagram = editor.current {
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
          try editor.apply(
            project.adding(
              text, kind: kind, in: diagram, at: editor.layoutMode == .manual ? editor.pending : nil
            ))
          editor.selection =
            ["system", "package"].contains(kind)
            ? editor.diagram?.containers?.last?.id : editor.elements.last?.id
          if editor.layoutMode == .manual, let id = editor.selection {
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
              try editor.apply(
                project.connecting(
                  id, target, kind: kind, label: text, in: diagram, destination: destination,
                  operation: operation))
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
  @State var query = ""
  @FocusState var focused: Bool
  var commands: [String] {
    var commands = ["Open Project", "New Project"]
    if editor.project != nil {
      commands += ["Close Project", "Zoom to Fit", "Export PNG", "Export SVG"]
      if !editor.readOnly {
        if editor.canSave { commands.append("Save") }
        commands.append("Add Diagram")
        if editor.diagram != nil {
          commands += ["Add Element", "Add Note"]
          if editor.layoutMode != .manual { commands.append("Layout") }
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
      case "Open Project": editor.choose()
      case "Close Project": editor.closeProject()
      case "Save": editor.save()
      case "Zoom to Fit": editor.fit()
      case "Add Element": editor.addElement()
      case "Layout":
        editor.layout()
      case "Duplicate": editor.duplicate()
      case "Export PNG": editor.export("png")
      case "Export SVG": editor.export("svg")
      default: editor.action = command.replacingOccurrences(of: "Add ", with: "")
      }
    }
  }
}

private struct ConnectionMenu: View {
  let editor: Editor
  let sequence: Bool

  var body: some View {
    let title = localized(sequence ? "Message" : "Relation")
    let kinds = editor.connectionKinds
    Menu(title, systemImage: sequence ? "arrow.right.to.line" : "arrow.left.and.right") {
      ForEach(kinds, id: \.self) { kind in
        Button(localized(kind)) {
          editor.connectionTool = kind
          editor.selection = nil
        }
      }
    }.disabled(editor.readOnly).help(title).accessibilityLabel(title)
  }
}
