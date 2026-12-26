import GameCore

/// What the operator has in front of them.
public enum ReactorModule: Codable, Equatable, Sendable {
  case switchboard([SwitchColour])
  case pulse([Pulse])
  case level
  case twoKey(Lamp)
}

public enum ReactorAnswer: Equatable, Sendable {
  case switches([Bool])
  case number(Int)
  case angle(Double)
  case key(ReactorKey)
}

/// All that the operator's screen needs. Without anything from the manual.
public struct OperatorView: Codable, Equatable, Sendable {
  public struct Item: Codable, Equatable, Sendable {
    public let module: ReactorModule
    public let isSolved: Bool
  }

  public let level: ReactorLevel
  public let serial: SerialNumber
  public let items: [Item]
  public let secondsLeft: Double?
  public let strikes: Int
  /// From 0 to 1, while the right angle is held.
  public let holdProgress: Double
}

/// A round in progress. Lives only on the operator's phone.
public struct Reactor: Codable, Equatable, Sendable {
  public static let maximumStrikes = 3
  static let tolerance = 3.0
  static let holdTime = 2.0
  /// How far apart the two keys may be pressed.
  static let keyWindow = 0.5

  private struct Press: Codable, Equatable {
    let module: Int
    let key: ReactorKey
    let time: Double
  }

  public let level: ReactorLevel
  public let manualSeed: UInt64
  public let serial: SerialNumber
  public private(set) var modules: [ReactorModule]
  public private(set) var solved: Set<Int> = []
  public private(set) var strikes = 0
  public private(set) var secondsLeft: Double?
  private var held: [Int: Double] = [:]
  private var operatorPress: Press?
  private var expertPress: Double?

  /// `moduleSeed` is used here and not kept. It must be unrelated to `manualSeed`, which the
  /// expert's phone knows.
  public init(level: ReactorLevel, manualSeed: UInt64, moduleSeed: UInt64) {
    (self.level, self.manualSeed, secondsLeft) = (level, manualSeed, level.seconds)
    var generator = SplitMix64(seed: moduleSeed)
    serial = SerialNumber(using: &generator)
    var kinds = [0, 1, 2, 3]
    if level != .tutorial { generator.shuffle(&kinds) }
    modules = (0..<level.moduleCount).map { index in
      switch kinds[index % kinds.count] {
      case 0:
        return .switchboard(
          (0..<5).map { _ in
            SwitchColour.allCases[generator.next(below: SwitchColour.allCases.count)]
          })
      case 1:
        let patterns = ReactorManual.pulsePatterns(for: level)
        return .pulse(patterns[generator.next(below: patterns.count)])
      // One angle belongs to the serial number, so a second level would be the same again.
      case 2 where index < kinds.count: return .level
      default: return .twoKey(Lamp.allCases[generator.next(below: level.lamps)])
      }
    }
  }

  public var isWon: Bool { solved.count == modules.count }
  public var isLost: Bool {
    !isWon && level != .tutorial && (strikes >= Self.maximumStrikes || secondsLeft == 0)
  }
  public var isOver: Bool { isWon || isLost }

  public var operatorView: OperatorView {
    OperatorView(
      level: level, serial: serial,
      items: modules.enumerated().map { .init(module: $1, isSolved: solved.contains($0)) },
      secondsLeft: secondsLeft, strikes: strikes,
      holdProgress: min(1, (held.values.max() ?? 0) / Self.holdTime))
  }

  /// Whether an answer solves a module. Angles still have to be held, and keys pressed together.
  public static func isCorrect(
    _ answer: ReactorAnswer, for module: ReactorModule, serial: SerialNumber,
    manual: ReactorManual
  ) -> Bool {
    switch (module, answer) {
    case (.switchboard(let colours), .switches(let positions)):
      manual.switchRules.first { $0.condition.matches(colours, serial: serial) }?.positions
        == positions
    case (.pulse(let pattern), .number(let number)):
      manual.pulseCodes.first { $0.pattern == pattern }?.number == number
    case (.level, .angle(let angle)):
      abs(angle - Double(manual.angles[serial.lastDigit])) <= tolerance
    case (.twoKey(let lamp), .key(let key)):
      manual.lampKeys.first { $0.lamp == lamp }?.key == key
    default: false
    }
  }

  public mutating func advance(by seconds: Double) {
    guard !isOver, let left = secondsLeft else { return }
    secondsLeft = max(0, left - max(0, seconds))
  }

  /// Answers a switchboard or a pulse. A wrong answer is a strike.
  public mutating func submit(_ answer: ReactorAnswer, to index: Int) {
    guard isOpen(index) else { return }
    switch answer {
    case .switches, .number: judge(answer, at: index)
    case .angle, .key: break
    }
  }

  /// Call often with the current angle. It has to stay right for two seconds.
  public mutating func hold(_ angle: Double, at index: Int, for seconds: Double) {
    guard isOpen(index), case .level = modules[index] else { return }
    guard isCorrect(.angle(angle), at: index) else {
      held[index] = nil
      return
    }
    held[index, default: 0] += max(0, seconds)
    if held[index, default: 0] >= Self.holdTime - 1e-6 {
      held[index] = nil
      solved.insert(index)
    }
  }

  /// Both times are on the operator's clock.
  public mutating func pressKey(_ key: ReactorKey, at index: Int, time: Double) {
    guard isOpen(index), case .twoKey = modules[index] else { return }
    operatorPress = Press(module: index, key: key, time: time)
    comparePresses()
  }

  public mutating func expertPressedKey(time: Double) {
    guard !isOver, time.isFinite else { return }
    expertPress = time
    comparePresses()
  }

  /// Pressing too far apart is not a strike, but the wrong key is.
  private mutating func comparePresses() {
    guard let mine = operatorPress, let theirs = expertPress else { return }
    if abs(mine.time - theirs) <= Self.keyWindow {
      (operatorPress, expertPress) = (nil, nil)
      if isOpen(mine.module) { judge(.key(mine.key), at: mine.module) }
    } else if mine.time < theirs {
      operatorPress = nil
    } else {
      expertPress = nil
    }
  }

  private func isOpen(_ index: Int) -> Bool {
    !isOver && modules.indices.contains(index) && !solved.contains(index)
  }

  private func isCorrect(_ answer: ReactorAnswer, at index: Int) -> Bool {
    Self.isCorrect(
      answer, for: modules[index], serial: serial,
      manual: ReactorManual(seed: manualSeed, level: level))
  }

  private mutating func judge(_ answer: ReactorAnswer, at index: Int) {
    if isCorrect(answer, at: index) { solved.insert(index) } else { strikes += 1 }
  }
}

/// Finds how far the other phone's clock is from this one's, from messages that go there and
/// back. The fastest one gives the best answer.
public struct ClockComparison: Equatable, Sendable {
  private var fastest = Double.infinity
  private var offset = 0.0

  public init() {}

  /// `sent` and `received` are on this clock, and `answered` is on the other.
  public mutating func add(sent: Double, answered: Double, received: Double) {
    let duration = received - sent
    guard duration >= 0, duration < fastest, answered.isFinite else { return }
    fastest = duration
    offset = answered - (sent + received) / 2
  }

  /// A time on the other clock as this one shows it, or nil before the first comparison.
  public func local(_ time: Double) -> Double? {
    fastest.isFinite && time.isFinite ? time - offset : nil
  }
}
