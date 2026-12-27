import SwiftUI

struct InlineNameField: View {
  let title: String
  @Binding var text: String
  let commit: () -> Void
  let cancel: () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    TextField(title, text: $text)
      .textFieldStyle(.plain)
      .font(.system(size: 13)).padding(.horizontal, 6).frame(height: 26)
      .background(Brand.paper, in: RoundedRectangle(cornerRadius: 6))
      .overlay {
        RoundedRectangle(cornerRadius: 6).strokeBorder(Brand.violet, lineWidth: 1.5)
          .allowsHitTesting(false)
      }
      .background(CommitOnOutsideClick(commit: commit))
      .focused($focused)
      .task {
        await Task.yield()
        if !Task.isCancelled { focused = true }
      }
      .onSubmit { commit() }
      .onExitCommand { cancel() }
      .onChange(of: focused) { if !focused { commit() } }
  }
}

/// Empty sidebar space and toolbar buttons don't necessarily take keyboard focus.
/// Finish the edit before the original click reaches its destination.
struct CommitOnOutsideClick: NSViewRepresentable {
  let submit: () -> Bool

  init(commit: @escaping () -> Void) {
    submit = {
      commit()
      return true
    }
  }

  static func validating(_ submit: @escaping () -> Bool) -> Self {
    Self(submit: submit)
  }

  private init(submit: @escaping () -> Bool) { self.submit = submit }

  func makeNSView(context: Context) -> Observer { Observer() }
  func updateNSView(_ view: Observer, context: Context) { view.submit = submit }

  final class Observer: NSView {
    var submit: (() -> Bool)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
      guard let window else { return }
      monitor = NSEvent.addLocalMonitorForEvents(
        matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
      ) { [weak self, weak window] event in
        guard let self, let window, event.window === window,
          event.type == .keyDown
            ? (event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "s")
            : !bounds.contains(convert(event.locationInWindow, from: nil))
        else { return event }
        return submit?() == false ? nil : event
      }
    }
  }
}
