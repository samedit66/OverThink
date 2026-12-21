import SwiftUI

struct AlinaPlacement {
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

struct Alina: View {
  let editor: Editor
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("alinaCorner") private var corner = 3
  @AppStorage("alinaPositionX") private var positionX: Double?
  @AppStorage("alinaPositionY") private var positionY: Double?
  @GestureState private var dragPosition: CGPoint?
  @State private var activity = AlinaPose.eiffel
  @State private var reaction: AlinaPose?
  @State private var started = Date.now
  @State private var hovering = false
  @State private var sleeping = false
  @State private var clicks = 0
  @State private var lastClick = Date.distantPast

  private var pose: AlinaPose {
    reaction ?? (hovering ? .look : sleeping ? .sleep : activity)
  }

  private func react(_ name: AlinaPose) {
    started = .now
    reaction = name
  }

  var body: some View {
    GeometryReader { area in
      let placement = AlinaPlacement(canvas: area.size)
      let saved = CGPoint(
        x: positionX ?? Double(corner & 1), y: positionY ?? Double((corner >> 1) & 1))
      let title = localized(activity.title)
      AlinaSprite(pose: pose, moving: phase == .active && !reduced)
        .frame(width: placement.size, height: placement.size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localized("Alina") + " · " + title)
        .contentShape(RoundedRectangle(cornerRadius: 28))
        .help(localized("Alina") + " · " + title)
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
    .task(id: phase) {
      guard phase == .active else { return }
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
          if elapsed >= 24 {
            activity = AlinaPose.activities.filter { $0 != activity }
              .randomElement()!
            elapsed = 0
          }
        }
        try? await Task.sleep(for: .seconds(1))
      }
    }
  }
}

enum AlinaPose: String, CaseIterable {
  case eiffel = "Eiffel"
  case compilers = "Compilers"
  case git = "Git"
  case embroidery = "Embroidery"
  case look = "Look"
  case sleep = "Sleep"
  case wave = "Wave"
  case annoyed = "Annoyed"
  case joy = "Joy"

  static let activities: [Self] = [.eiffel, .compilers, .git, .embroidery]

  var title: String {
    switch self {
    case .eiffel: "The Eiffel programming language"
    case .compilers: "Building compilers"
    default: rawValue
    }
  }

  typealias Frame = (name: String, milliseconds: Int)

  // Each pose starts from the same resting position. Play the sequence
  // backwards to put the current prop away before taking the next one.
  private var entrance: [Frame] {
    switch self {
    case .eiffel, .compilers, .git:
      [(rawValue + "Side", 140), (rawValue + "Closed", 150), (rawValue + "Lower", 130)]
    case .embroidery: [("HoopSide", 150), ("HoopLap", 160)]
    case .wave: [("Raise", 110)]
    case .sleep: [("Drowsy", 550)]
    case .joy: [("Smile", 150)]
    case .look, .annoyed: []
    }
  }

  func transition(from previous: Self) -> [Frame] {
    guard previous != self else { return [] }
    var steps = Array(previous.entrance.reversed())
    if previous != .look && self != .look { steps.append(("Look", 150)) }
    return steps + entrance
  }

  var frames: [Frame] {
    switch self {
    case .eiffel, .compilers, .git:
      [
        (rawValue, 1800), (rawValue + "Blink", 120), (rawValue, 2200),
        (rawValue + "Lift", 120), (rawValue + "Turn", 110), (rawValue + "Fall", 120),
        (rawValue + "Lower", 100), (rawValue, 1050),
      ]
    case .embroidery:
      [("Embroidery", 620), ("Stitch", 190), ("Pull", 320), ("Stitch", 170), ("Embroidery", 170)]
    case .sleep: [("Sleep", 1450), ("Nod", 1300)]
    case .wave: [("WaveIn", 140), ("Wave", 180), ("WaveIn", 120)]
    case .joy: [("Cheer", 120), ("Joy", 420), ("Cheer", 110), ("Smile", 180)]
    case .look, .annoyed: [(rawValue, 1600)]
    }
  }

  static let spriteNames = Set(allCases.flatMap { ($0.frames + $0.entrance).map(\.name) })
}

private struct AlinaSprite: View {
  let pose: AlinaPose
  let moving: Bool
  @State private var current: String?
  @State private var previous: AlinaPose?
  private static let sprites = Dictionary(
    uniqueKeysWithValues:
      AlinaPose.spriteNames.compactMap { name -> (String, NSImage)? in
        guard let url = appResources.url(forResource: "Alina" + name, withExtension: "png"),
          let image = NSImage(contentsOf: url)
        else { return nil }
        return (name, image)
      })

  private func play(_ sequence: [AlinaPose.Frame]) async throws {
    for frame in sequence {
      try Task.checkCancellation()
      current = frame.name
      try await Task.sleep(for: .milliseconds(frame.milliseconds))
    }
  }

  var body: some View {
    let name = moving ? current ?? pose.rawValue : pose.rawValue
    Group {
      if let image = Self.sprites[name] {
        Image(nsImage: image).resizable().interpolation(.high)
      }
    }
    .task(id: moving ? pose : nil) {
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
        repeat { try await play(loop) } while loop.count > 1
      } catch { return }
    }
  }
}
