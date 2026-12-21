import SwiftUI

struct Alina: View {
  let editor: Editor
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("alinaCorner") private var corner = 3
  @GestureState private var translation = CGSize.zero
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
      let size = min(160, area.size.width, area.size.height)
      let x = corner & 1 == 0 ? size / 2 : area.size.width - size / 2
      let y = corner & 2 == 0 ? size / 2 : area.size.height - size / 2
      let title = localized(activity.title)
      AlinaSprite(pose: pose, moving: phase == .active && !reduced)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localized("Alina") + " · " + title)
        .contentShape(Capsule().inset(by: 5))
        .help(localized("Alina") + " · " + title)
        .onHover { hovering = $0 }
        .onTapGesture {
          clicks = Date.now.timeIntervalSince(lastClick) < 0.7 ? clicks + 1 : 1
          lastClick = .now
          react(clicks >= 3 ? .annoyed : .wave)
        }
        .gesture(
          DragGesture(minimumDistance: 5).updating($translation) { value, state, _ in
            state = value.translation
          }.onEnded { value in
            corner =
              (x + value.translation.width > area.size.width / 2 ? 1 : 0)
              + (y + value.translation.height > area.size.height / 2 ? 2 : 0)
          }
        )
        .position(x: x + translation.width, y: y + translation.height)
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
