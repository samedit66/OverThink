import SwiftUI

protocol CompanionPose: RawRepresentable, Hashable where RawValue == String {
  typealias Frame = (name: String, milliseconds: Int)
  static var character: String { get }
  static var initial: Self { get }
  static var activities: [Self] { get }
  static var spriteNames: Set<String> { get }
  static var wave: Self { get }
  static var annoyed: Self { get }
  static var joy: Self { get }
  var hovered: Self { get }
  var activitySeconds: Int { get }
  static var sleep: Self { get }
  var title: String { get }
  var frames: [Frame] { get }
  var repeats: Bool { get }
  func transition(from previous: Self) -> [Frame]
}

struct CompanionPlacement {
  let canvas: CGSize
  var size: CGFloat { min(160, canvas.width, canvas.height) }

  // Fractions describe the available travel, so both edges survive a resize.
  func moved(from position: CGPoint, by delta: CGSize) -> CGPoint {
    func axis(_ value: CGFloat, _ distance: CGFloat, _ length: CGFloat) -> CGFloat {
      guard length > size else { return value }
      return min(1, max(0, value + distance / (length - size)))
    }
    return CGPoint(
      x: axis(position.x, delta.width, canvas.width),
      y: axis(position.y, delta.height, canvas.height))
  }

  func center(at position: CGPoint) -> CGPoint {
    CGPoint(
      x: size / 2 + position.x * (canvas.width - size),
      y: size / 2 + position.y * (canvas.height - size))
  }
}

struct Companion<Pose: CompanionPose>: View {
  let editor: Editor
  @Environment(\.scenePhase) private var phase
  @AppStorage("pauseDecorations") private var paused = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("alinaCorner") private var corner = 3
  @AppStorage("alinaPositionX") private var positionX: Double?
  @AppStorage("alinaPositionY") private var positionY: Double?
  @GestureState private var dragPosition: CGPoint?
  @State private var activity = Pose.initial
  @State private var reaction: Pose?
  @State private var started = Date.now
  @State private var hovering = false
  @State private var sleeping = false
  @State private var clicks = 0
  @State private var lastClick = Date.distantPast

  private var pose: Pose {
    reaction ?? (hovering ? activity.hovered : sleeping ? .sleep : activity)
  }

  private func react(_ name: Pose) {
    started = .now
    reaction = name
  }

  var body: some View {
    GeometryReader { area in
      let placement = CompanionPlacement(canvas: area.size)
      let saved = CGPoint(
        x: positionX ?? Double(corner & 1), y: positionY ?? Double((corner >> 1) & 1))
      let title = localized(activity.title)
      CompanionSprite(pose: pose, moving: phase == .active && !reduced && !paused)
        .frame(width: placement.size, height: placement.size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localized(Pose.character) + " · " + title)
        .contentShape(RoundedRectangle(cornerRadius: 28))
        .help(localized(Pose.character) + " · " + title)
        .onHover { hovering = $0 }
        .gesture(
          DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($dragPosition) { value, state, _ in
              state = placement.moved(from: saved, by: value.translation)
            }
            .onEnded { value in
              let target = placement.moved(from: saved, by: value.translation)
              positionX = target.x
              positionY = target.y
            }
            .exclusively(
              before: TapGesture().onEnded {
                clicks = Date.now.timeIntervalSince(lastClick) < 0.7 ? clicks + 1 : 1
                lastClick = .now
                react(clicks >= 3 ? .annoyed : .wave)
              })
        )
        .position(placement.center(at: dragPosition ?? saved))
    }
    .onChange(of: editor.saveCount) {
      if phase == .active && reaction == nil && Int.random(in: 0..<4) == 0 { react(.joy) }
    }
    .task(id: started) {
      try? await Task.sleep(for: .seconds(1.6))
      if !Task.isCancelled { reaction = nil }
    }
    .task(id: phase == .active && !paused && !reduced) {
      guard phase == .active && !paused && !reduced else { return }
      var elapsed = 0
      var lastInput = ContinuousClock.now
      sleeping = false
      let monitor = NSEvent.addLocalMonitorForEvents(
        matching: [
          .keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged,
        ]
      ) { event in
        lastInput = .now
        if sleeping { sleeping = false }
        return event
      }
      defer { if let monitor { NSEvent.removeMonitor(monitor) } }
      while !Task.isCancelled {
        sleeping = lastInput.duration(to: .now) >= .seconds(90)
        if !sleeping && !hovering && reaction == nil {
          elapsed += 1
          if elapsed >= activity.activitySeconds {
            activity = Pose.activities.filter { $0 != activity }
              .randomElement()!
            elapsed = 0
          }
        }
        try? await Task.sleep(for: .seconds(1))
      }
    }
  }
}

private struct CompanionSprite<Pose: CompanionPose>: View {
  let pose: Pose
  let moving: Bool
  @State private var current: String?
  @State private var previous: Pose?
  @State private var sprites: [String: NSImage] = [:]

  private func play(_ sequence: [Pose.Frame]) async throws {
    for frame in sequence {
      try Task.checkCancellation()
      current = frame.name
      try await Task.sleep(for: .milliseconds(frame.milliseconds))
    }
  }

  var body: some View {
    let name = moving ? current ?? pose.rawValue : pose.rawValue
    Group {
      if let image = sprites[name] {
        Image(nsImage: image).resizable().interpolation(.high)
      } else {
        Color.clear
      }
    }
    .task(id: moving ? pose : nil) {
      if sprites.isEmpty {
        for key in Pose.spriteNames {
          if let url = appResources.url(forResource: Pose.character + key, withExtension: "png") {
            sprites[key] = NSImage(contentsOf: url)
          }
        }
      }
      guard moving else {
        current = nil
        previous = nil
        return
      }
      let start = previous ?? pose
      previous = pose
      do {
        try await play(pose.transition(from: start))
        let loop = pose.frames
        repeat { try await play(loop) } while pose.repeats
      } catch { return }
    }
  }
}
