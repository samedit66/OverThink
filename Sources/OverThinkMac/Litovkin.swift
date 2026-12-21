enum LitovkinPose: String, CaseIterable, CompanionPose {
  case reading = "Read"
  case drawing = "Ready"
  case greeting = "Wave"
  case resting = "Blink"
  case paused = "Close"

  static let character = "Litovkin"
  var repeats: Bool { self == .reading }
  static let initial = Self.reading
  static let activities: [Self] = [.reading, .drawing]
  static let wave = Self.greeting
  static let joy = Self.greeting
  static let annoyed = Self.paused
  var hovered: Self { self == .drawing ? .drawing : .paused }
  var activitySeconds: Int { self == .drawing ? 10 : 14 }
  static let sleep = Self.resting

  var title: String {
    self == .drawing ? "UML class diagram" : "UML"
  }

  private static let rise: [Frame] = [("Close", 240), ("Lean", 160), ("Rise", 170), ("Turn", 220)]

  func transition(from previous: Self) -> [Frame] {
    guard self != previous else { return [] }
    let wasStanding = previous == .drawing || previous == .greeting
    let standing = self == .drawing || self == .greeting
    var steps: [Frame] = []
    if previous == .drawing { steps.append(("Roll", 140)) }
    if wasStanding != standing {
      steps += standing ? Self.rise : Array(Self.rise.reversed())
    }
    if self == .drawing { steps.append(("Roll", 150)) }
    return steps
  }

  var frames: [Frame] {
    switch self {
    case .reading:
      [("Read", 1600), ("Blink", 120), ("Read", 1150), ("Page", 350), ("Read", 1200)]
    case .drawing:
      [
        ("Ready", 360), ("Top", 510), ("Shape", 640), ("Point", 180),
        ("Branch", 520), ("Left", 490), ("Circle", 650), ("Cross", 190),
        ("Right", 460), ("Rect", 740), ("Back", 180), ("Finish", 250), ("Check", 2400),
      ]
    case .greeting, .resting, .paused: [(rawValue, 1000)]
    }
  }

  static let spriteNames = Set(
    allCases.flatMap { $0.frames.map(\.name) } + rise.map(\.name) + ["Roll"])
}
