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
  /// From 0 to 1, while any angle is held. It must not tell whether the angle is right.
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

  /// An angle being held, right or wrong.
  private struct Steady: Codable, Equatable {
    let module: Int
    let angle: Double
    var time = 0.0
    var wasEverRight = false
  }

  public let level: ReactorLevel
  public let manualSeed: UInt64
  public let serial: SerialNumber
  public private(set) var modules: [ReactorModule]
  public private(set) var solved: Set<Int> = []
  public private(set) var strikes = 0
  public private(set) var secondsLeft: Double?
  /// How long the right angle has been held. Not shown to anyone.
  private var held: [Int: Double] = [:]
  private var steady: Steady?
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
      holdProgress: min(1, (steady?.time ?? 0) / Self.holdTime))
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

  /// Call often with the current angle, while the player means to hold it. It has to stay right
  /// for two seconds. Holding a wrong one for as long is a strike, because otherwise the
  /// operator could try them all without asking.
  public mutating func hold(_ angle: Double, at index: Int, for seconds: Double) {
    guard isOpen(index), case .level = modules[index], angle.isFinite else { return }
    let isRight = isCorrect(.angle(angle), at: index)
    held[index] = isRight ? held[index, default: 0] + max(0, seconds) : nil
    if held[index, default: 0] >= Self.holdTime - 1e-6 {
      release(index)
      solved.insert(index)
      return
    }

    // As wide as the range around the right angle, so that slowly passing it costs a strike too.
    var current = steady ?? Steady(module: index, angle: angle)
    if current.module != index || abs(current.angle - angle) > 2 * Self.tolerance {
      current = Steady(module: index, angle: angle)
    }
    current.time += max(0, seconds)
    current.wasEverRight = current.wasEverRight || isRight
    steady = current
    guard current.time >= Self.holdTime - 1e-6 else { return }
    steady = nil
    if !current.wasEverRight { strikes += 1 }
  }

  /// The player stopped holding the angle.
  public mutating func release(_ index: Int) {
    held[index] = nil
    if steady?.module == index { steady = nil }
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

  /// Times from before a break mean nothing after it.
  public mutating func forgetPresses() { (operatorPress, expertPress) = (nil, nil) }

  /// Whether a saved round could have been played.
  public var isPossible: Bool {
    (0...9).contains(serial.lastDigit) && modules.count == level.moduleCount
      && solved.allSatisfy(modules.indices.contains) && (0...10_000).contains(strikes)
      && (secondsLeft == nil) == (level.seconds == nil)
      && (secondsLeft ?? 0).isFinite && (0...(level.seconds ?? 0)).contains(secondsLeft ?? 0)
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
/// back. The fastest of the latest ones gives the best answer.
public struct ClockComparison: Equatable, Sendable {
  private struct Sample: Equatable {
    let duration: Double
    let offset: Double
  }

  private static let kept = 10
  private var samples: [Sample] = []

  public init() {}

  /// `sent` and `received` are on this clock, and `answered` is on the other.
  public mutating func add(sent: Double, answered: Double, received: Double) {
    let duration = received - sent
    guard duration >= 0, duration.isFinite, answered.isFinite else { return }
    samples.append(Sample(duration: duration, offset: answered - (sent + received) / 2))
    samples = samples.suffix(Self.kept)
  }

  /// A time on the other clock as this one shows it, or nil before the first comparison.
  public func local(_ time: Double) -> Double? {
    guard time.isFinite, let best = samples.min(by: { $0.duration < $1.duration }) else {
      return nil
    }
    return time - best.offset
  }
}
