import GameCore

public enum ReactorLevel: String, Codable, CaseIterable, Sendable {
  /// All four modules, without a time limit or a way to lose.
  case tutorial
  case one, two, three

  public var seconds: Double? {
    switch self {
    case .tutorial: nil
    case .one: 180
    case .two: 160
    case .three: 140
    }
  }
  public var moduleCount: Int {
    switch self {
    case .tutorial, .two: 4
    case .one: 3
    case .three: 6
    }
  }
  /// How long each list in the manual is.
  var switchRules: Int { [3, 4, 6, 8][index] }
  var pulses: Int { [4, 6, 8, 12][index] }
  var lamps: Int { [3, 4, 6, 8][index] }

  private var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

public enum SwitchColour: String, Codable, CaseIterable, Sendable {
  case red, yellow, green, blue, white
}

public enum Pulse: String, Codable, Sendable { case short, long }

public enum Lamp: String, Codable, CaseIterable, Sendable {
  case amber, violet, teal, rose, lime, silver, copper, indigo
}

public enum ReactorKey: String, Codable, CaseIterable, Sendable { case a, b, c }

public enum SwitchCondition: Codable, Hashable, Sendable {
  /// Two or more switches have this colour.
  case several(SwitchColour)
  case none(SwitchColour)
  /// Counted from 1 on the left.
  case position(Int, SwitchColour)
  case sameEnds
  case evenSerial
  /// Always true. The last rule.
  case otherwise

  public func matches(_ colours: [SwitchColour], serial: SerialNumber) -> Bool {
    switch self {
    case .several(let colour): colours.count { $0 == colour } >= 2
    case .none(let colour): !colours.contains(colour)
    case .position(let place, let colour):
      colours.indices.contains(place - 1) && colours[place - 1] == colour
    case .sameEnds: colours.first == colours.last
    case .evenSerial: serial.lastDigit.isMultiple(of: 2)
    case .otherwise: true
    }
  }
}

/// Printed on the reactor, like "KV-27".
public struct SerialNumber: Codable, Equatable, Sendable {
  public let text: String
  public let lastDigit: Int

  init(using generator: inout SplitMix64) {
    // Without letters that sound or look like others.
    let letters = Array("FHJKLRVWXZ")
    let first = letters[generator.next(below: letters.count)]
    let second = letters[generator.next(below: letters.count)]
    lastDigit = generator.next(below: 10)
    text = "\(first)\(second)-\(generator.next(below: 9) + 1)\(lastDigit)"
  }
}

/// The rules for one round, which only the expert may see. Everything comes from its own seed.
public struct ReactorManual: Codable, Equatable, Sendable {
  /// Raise this whenever the same seed would give another manual.
  public static let generatorVersion = 1
  public static let numbers = 1...20

  public struct SwitchRule: Codable, Equatable, Sendable {
    public let condition: SwitchCondition
    /// True is up.
    public let positions: [Bool]
  }
  public struct PulseCode: Codable, Equatable, Sendable {
    public let pattern: [Pulse]
    public let number: Int
  }
  public struct LampKey: Codable, Equatable, Sendable {
    public let lamp: Lamp
    public let key: ReactorKey
  }

  public let level: ReactorLevel
  /// The first rule that matches counts.
  public let switchRules: [SwitchRule]
  public let pulseCodes: [PulseCode]
  /// In degrees for each last digit of the serial number. Right side down is positive.
  public let angles: [Int]
  public let lampKeys: [LampKey]

  public init(seed: UInt64, level: ReactorLevel) {
    var generator = SplitMix64(seed: seed)
    self.level = level

    var conditions: [SwitchCondition] = []
    while conditions.count < level.switchRules {
      let colour = SwitchColour.allCases[generator.next(below: SwitchColour.allCases.count)]
      let condition: SwitchCondition =
        switch generator.next(below: 8) {
        case 0, 1: .several(colour)
        case 2: .none(colour)
        case 3: .sameEnds
        case 4: .evenSerial
        default: .position(generator.next(below: 5) + 1, colour)
        }
      if !conditions.contains(condition) { conditions.append(condition) }
    }
    var patterns = Array(0..<32)
    generator.shuffle(&patterns)
    switchRules = zip(conditions + [.otherwise], patterns).map { condition, bits in
      SwitchRule(condition: condition, positions: (0..<5).map { bits >> $0 & 1 == 1 })
    }

    var numbers = Array(Self.numbers)
    generator.shuffle(&numbers)
    var pulses = Self.pulsePatterns(for: level)
    generator.shuffle(&pulses)
    pulseCodes = zip(pulses, numbers).map { PulseCode(pattern: $0, number: $1) }

    // Far enough from level that nobody holds the angle by accident.
    let choices = (2...8).flatMap { [5 * $0, -5 * $0] }
    angles = (0..<10).map { _ in choices[generator.next(below: choices.count)] }
    lampKeys = Lamp.allCases.prefix(level.lamps).map {
      LampKey(lamp: $0, key: ReactorKey.allCases[generator.next(below: 3)])
    }
  }

  /// The patterns a level uses. Always the same ones, so that a module can be made without
  /// knowing the manual.
  static func pulsePatterns(for level: ReactorLevel) -> [[Pulse]] {
    let three = (0..<8).map { bits in (0..<3).map { bits >> $0 & 1 == 1 ? Pulse.long : .short } }
    let four = (0..<16).map { bits in (0..<4).map { bits >> $0 & 1 == 1 ? Pulse.long : .short } }
    return Array((three + four).prefix(level.pulses))
  }
}
