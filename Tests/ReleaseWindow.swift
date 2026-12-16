import AppKit
import OverThinkCore

// Draw the same scene as the editor in a real window paced by the display.
@MainActor final class ProfileView: NSView {
  let preview: OverThinkCore.Preview
  var frameCount = 0
  var started: CFTimeInterval = 0
  var link: CADisplayLink?
  init(_ project: Project) throws {
    preview = try OverThinkCore.Preview(project: project, diagram: project.diagrams[0])
    super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 620))
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  func start() {
    link = displayLink(target: self, selector: #selector(tick))
    link?.add(to: .main, forMode: .common)
  }
  @objc func tick() { needsDisplay = true }
  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    NSColor.white.setFill()
    bounds.fill()
    c.saveGState()
    c.translateBy(x: -CGFloat(frameCount * 2), y: -CGFloat(frameCount))
    preview.drawScene(c)
    c.restoreGState()
    frameCount += 1
    if frameCount == 12 { started = CACurrentMediaTime() }
    if frameCount == 192 {
      print("Window redraws per second", 180 / (CACurrentMediaTime() - started))
      link?.invalidate()
      exit(0)
    }
  }
}

let app = NSApplication.shared
let view = try ProfileView(ProjectFile(URL(fileURLWithPath: CommandLine.arguments[1])).project)
let window = NSWindow(
  contentRect: view.bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "OverThink · redraw test"
window.contentView = view
window.center()
window.makeKeyAndOrderFront(nil)
view.start()
DispatchQueue.main.asyncAfter(deadline: .now() + 15) { exit(1) }
app.run()
