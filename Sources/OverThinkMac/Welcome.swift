import SwiftUI

enum Brand {
  @MainActor static let mark =
    appResources.url(forResource: "Mark", withExtension: "png")
    .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage!
  static let violet = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.75, green: 0.55, blue: 1, alpha: 1)
        : NSColor(srgbRed: 0.43, green: 0.14, blue: 0.8, alpha: 1)
    })
}

struct Welcome: View {
  let editor: Editor
  @AppStorage("showQuotes") private var showQuotes = true

  var body: some View {
    VStack(spacing: 0) {
      Garland()
      GeometryReader { viewport in
        ScrollView {
          VStack(spacing: 12) {
            Image(nsImage: Brand.mark).resizable().scaledToFit()
              .frame(width: 132, height: 132).clipShape(RoundedRectangle(cornerRadius: 28))
              .accessibilityHidden(true)
            Text("Over\(Text("Think").foregroundStyle(Brand.violet))")
              .font(.system(size: 34, weight: .bold)).tracking(-1)
            if showQuotes {
              Text(verbatim: editor.welcomeQuote.text).font(.title3).lineSpacing(3)
                .multilineTextAlignment(.center).frame(maxWidth: 510).fixedSize(
                  horizontal: false, vertical: true)
              HStack {
                Text(verbatim: "— \(editor.welcomeQuote.author)").foregroundStyle(.secondary)
                if editor.project == nil {
                  Button(localized("Next Quote"), systemImage: "arrow.triangle.2.circlepath") {
                    editor.welcomeQuote = .next(excluding: editor.welcomeQuote)
                  }.labelStyle(.iconOnly).buttonStyle(.borderless).help(localized("Next Quote"))
                }
              }
            }
            HStack(spacing: 10) {
              if editor.project == nil {
                Button(localized("New Project")) { editor.newProject() }.buttonStyle(
                  .borderedProminent)
              } else {
                Button(localized("Add Diagram")) { editor.chooseDiagramKind() }.disabled(
                  editor.readOnly)
              }
              Button(localized("Open Project…")) { editor.choose() }
            }.controlSize(.large).padding(.top, 12)
          }.padding(20).frame(maxWidth: .infinity, minHeight: viewport.size.height)
        }.scrollBounceBehavior(.basedOnSize)
      }
    }
    .background(
      LinearGradient(
        colors: [Color(nsColor: .textBackgroundColor), Color(nsColor: .windowBackgroundColor)],
        startPoint: .center, endPoint: .bottom))
  }
}
