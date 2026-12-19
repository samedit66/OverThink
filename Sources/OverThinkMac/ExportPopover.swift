import OverThinkCore
import SwiftUI

@MainActor
func copyExport(_ data: Data, format: String, to board: NSPasteboard) throws {
  let item = NSPasteboardItem()
  let prepared: Bool
  switch format {
  case "png": prepared = item.setData(data, forType: .png)
  case "pdf": prepared = item.setData(data, forType: .pdf)
  default: prepared = item.setString(String(decoding: data, as: UTF8.self), forType: .string)
  }
  guard prepared else { throw ProjectError(localized("Cannot copy to clipboard")) }
  board.clearContents()
  guard board.writeObjects([item]) else {
    throw ProjectError(localized("Cannot copy to clipboard"))
  }
}

struct ExportPopover: View {
  enum Scope: String, CaseIterable {
    case diagram = "Current diagram"
    case selection = "Selected object"
    case all = "All Diagrams"
  }
  @Environment(\.colorScheme) private var scheme
  @Bindable var editor: Editor
  @State private var scope = Scope.diagram
  @State private var format = "png"
  @State private var copied = false
  private var graphical: Bool { ["png", "svg", "pdf"].contains(format) }

  var body: some View {
    VStack(spacing: 14) {
      if scope != .all {
        preview.frame(maxWidth: .infinity).frame(height: 148)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
          .clipShape(RoundedRectangle(cornerRadius: 10))
      }
      Grid(horizontalSpacing: 10, verticalSpacing: 8) {
        exportMenu(
          "Scope", selection: $scope, options: Scope.allCases,
          disabled: editor.selection == nil ? .selection : nil
        ) { localized($0.rawValue) }
        exportMenu("Format", selection: $format, options: ["png", "svg", "pdf", "puml", "mmd"]) {
          switch $0 {
          case "puml": "PlantUML"
          case "mmd": "Mermaid"
          default: $0.uppercased()
          }
        }
      }
      if graphical {
        DisclosureGroup(localized("Image options")) {
          VStack(alignment: .leading, spacing: 10) {
            if format == "png" {
              Picker(localized("PNG scale"), selection: $editor.exportScale) {
                ForEach(1...4, id: \.self) { Text("\($0)×").tag(Double($0)) }
              }.pickerStyle(.segmented)
            }
            Stepper(
              String(format: localized("Margin · %lld pt"), Int(editor.exportMargin)),
              value: $editor.exportMargin, in: 0...256, step: 4)
            Toggle(localized("Transparent background"), isOn: $editor.transparent)
          }.padding(.top, 8)
        }
      }
      Divider()
      HStack {
        if scope != .all {
          Button(
            localized(
              copied ? "Copied" : (format == "png" || format == "pdf" ? "Copy" : "Copy code")),
            systemImage: copied ? "checkmark" : "doc.on.doc"
          ) {
            editor.export(format, selected: scope == .selection, copy: true)
            if editor.error == nil { copied = true } else { editor.showExportOptions = false }
          }.disabled(copied)
            .task(id: copied) {
              guard copied else { return }
              try? await Task.sleep(for: .seconds(1))
              copied = false
            }
        }
        Spacer()
        Button(localized("Save…"), systemImage: "arrow.down.to.line") {
          editor.showExportOptions = false
          editor.export(format, selected: scope == .selection, all: scope == .all)
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width: 350)
      .onExitCommand { editor.showExportOptions = false }
      .onChange(of: editor.selection) { scope = .diagram }
  }

  // Draw the value and chevrons together so both follow the editor's appearance.
  private func exportMenu<Value: Hashable>(
    _ title: String, selection: Binding<Value>, options: [Value], disabled: Value? = nil,
    label: @escaping (Value) -> String
  ) -> some View {
    GridRow {
      Text(localized(title)).gridColumnAlignment(.trailing)
      Menu {
        Picker(localized(title), selection: selection) {
          ForEach(options, id: \.self) { value in
            Text(label(value)).tag(value).disabled(value == disabled)
          }
        }.pickerStyle(.inline)
      } label: {
        HStack {
          Text(label(selection.wrappedValue))
          Spacer()
          Image(systemName: "chevron.up.chevron.down").font(.caption)
        }
        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
      }
      .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
      .accessibilityLabel(localized(title))
      .accessibilityValue(label(selection.wrappedValue))
    }
  }

  @ViewBuilder private var preview: some View {
    if let project = editor.project, let diagram = editor.diagram,
      let view = try? project.exportDiagram(
        diagram, selection: scope == .selection ? editor.selection : nil)
    {
      if !graphical, let result = try? project.textExport(view, format: format) {
        ScrollView([.horizontal, .vertical]) {
          Text(String(decoding: result.data, as: UTF8.self)).font(.caption.monospaced()).padding(8)
        }
      } else if let scene = try? OverThinkCore.Preview(
        project: project, diagram: view, margin: editor.exportMargin), !scene.bounds.isEmpty
      {
        let transparent = editor.transparent
        Canvas { context, size in
          let rect = scene.bounds
          let scale = min(size.width / rect.width, size.height / rect.height)
          context.withCGContext { cg in
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -rect.midX, y: -rect.midY)
            if !transparent {
              cg.setFillColor(CGColor.white)
              cg.fill(rect)
            }
            scene.drawScene(cg)
          }
        }.padding(8)
      } else {
        Text(localized("Preview unavailable"))
      }
    }
  }
}
