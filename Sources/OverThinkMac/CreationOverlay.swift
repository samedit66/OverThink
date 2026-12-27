import OverThinkCore
import SwiftUI

extension Creation {
  @MainActor func sample(_ editor: Editor) -> OverThinkCore.Preview.Placement? {
    guard let type = editor.diagram?.type else { return nil }
    // A single line reserves the name field, even for wrapping use cases.
    let title = localized(kind).replacingOccurrences(of: " ", with: "\u{00a0}")
    return try? .init(
      diagram: type, kind: kind, title: title, size: size, palette: editor.canvasPalette)
  }
}

struct CreationOverlay: View {
  @Bindable var editor: Editor
  let creation: Creation
  var dragging = false

  var body: some View {
    let sample = creation.sample(editor)
    let scale = editor.zoom
    let viewport = editor.viewport
    let frame = sample?.frame ?? CGRect(x: 0, y: 0, width: 180, height: 40)
    let title = sample?.titleFrame ?? frame
    let origin =
      creation.point.map {
        CGPoint(
          x: $0.x * scale + editor.offset.width,
          y: (sample?.isParticipant == true ? 0 : $0.y) * scale + editor.offset.height)
      }
      ?? CGPoint(
        x: (viewport.width - frame.width * scale) / 2,
        y: (viewport.height - frame.height * scale) / 2)
    let width = min(
      max(1, viewport.width - 8),
      max(96, (creation.isContainer ? title.width + 24 : frame.width - 16) * scale))
    let classifier = ["class", "interface", "enumeration"].contains(creation.kind)
    let input =
      classifier
      ? Self.classField(
        frame: frame, origin: origin, scale: scale, viewport: viewport, title: title)
      : CGRect(
        x: max(4, min(viewport.width - width - 4, origin.x + title.midX * scale - width / 2)),
        y: max(4, min(viewport.height - 30, origin.y + title.midY * scale - 13)), width: width,
        height: 26)
    ZStack(alignment: .topLeading) {
      Canvas { context, _ in
        context.withCGContext { c in
          c.translateBy(x: origin.x, y: origin.y)
          c.scaleBy(x: scale, y: scale)
          if creation.isContainer { c.setAlpha(0.35) }
          sample?.draw(in: c)
        }
      }.allowsHitTesting(false)
      if !dragging {
        InlineNameField(
          title: localized(creation.kind), text: $editor.inlineName,
          commit: editor.finishCreation, cancel: { editor.creation = nil }
        )
        .frame(width: input.width)
        .offset(x: input.minX, y: input.minY)
      }
    }
  }

  static func classField(
    frame: CGRect, origin: CGPoint, scale: CGFloat, viewport: CGSize, title: CGRect
  ) -> CGRect {
    let inset = max(4, min(42, title.minX - frame.minX - 2))
    let width = min(max(1, viewport.width - 8), max(1, (frame.width - inset - 8) * scale))
    let x = origin.x + (frame.maxX - 8) * scale - width
    return CGRect(
      x: max(4, min(viewport.width - width - 4, x)),
      y: max(4, min(viewport.height - 30, origin.y + title.midY * scale - 13)), width: width,
      height: 26)
  }
}
