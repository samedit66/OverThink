enum AlinaPose: String, CaseIterable, CompanionPose {
  static let character = "Alina"
  var hovered: Self { .look }
  var activitySeconds: Int { 24 }
  var repeats: Bool { frames.count > 1 }
  static let initial = Self.eiffel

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
