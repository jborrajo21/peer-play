import Foundation
import GameCore

extension PoolRules: ComputerPlayable {
  /// How well the computer plays at a level.
  private struct Skill {
    /// How far its aim is off at most, in radians.
    let error: Double
    /// How many ideas it tries out in its head before a shot.
    let ideas: Int
    /// Whether it thinks of the next shot, and of what happens if its aim is a little off.
    let plans: Bool
  }

  private static func skill(_ difficulty: Difficulty) -> Skill {
    switch difficulty {
    case .easy: Skill(error: 0.045, ideas: 1, plans: false)
    case .medium: Skill(error: 0.016, ideas: 4, plans: false)
    case .hard: Skill(error: 0.004, ideas: 10, plans: true)
    }
  }

  /// A way to pocket a ball directly.
  struct Idea {
    let cueBall: Vector
    let angle: Double
    /// About how far the balls have to roll, more for thin cuts.
    let effort: Double
    /// From 0 to 1. Long and thin shots are hard.
    let ease: Double
  }

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    guard view.turn == player, !view.isRolling, let cueBall = view.balls[0],
      !view.targets.isEmpty, view.balls[8] != nil
    else { return nil }
    let skill = skill(difficulty)
    let canPlace = view.placing != .none
    func shoot(
      _ angle: Double, _ power: Double, _ spin: Vector = .zero, from place: Vector
    ) -> Move {
      let shot = PoolTable.Shot(
        angle: angle + generator.error(skill.error),
        power: min(1, max(0, power + generator.error(skill.error * 3))), spin: spin)
      return .shoot(shot, cueBall: canPlace ? place : nil)
    }

    if view.isBreak {
      let place = PoolTable.headSpot + Vector(generator.error(0.2), 0)
      let way = PoolTable.footSpot - place
      return shoot(atan2(way.y, way.x), 1, from: place)
    }

    var best: (value: Double, angle: Double, power: Double, spin: Vector, place: Vector)?
    func consider(_ angle: Double, _ power: Double, _ spin: Vector = .zero, from place: Vector) {
      let value = value(
        of: .init(angle: angle, power: power, spin: spin), from: place, in: view, skill)
      if value > best?.value ?? -.infinity { best = (value, angle, power, spin, place) }
    }
    let ideas = ideas(in: view, from: cueBall).sorted { $0.ease > $1.ease }.prefix(skill.ideas)
    for idea in ideas {
      let power = min(0.9, 0.12 + 0.2 * idea.effort)
      for power in skill.ideas == 1 ? [power] : [power, min(1, power * 1.5)] {
        consider(idea.angle, power, from: idea.cueBall)
      }
    }
    if skill.plans {
      // Perhaps the cue ball lies better afterwards if it rolls on or comes back.
      for idea in ideas.prefix(4) {
        for height in [-0.7, 0.7] {
          let power = min(1, 0.2 + 0.25 * idea.effort)
          consider(idea.angle, power, Vector(0, height), from: idea.cueBall)
        }
      }
    }
    // Without a way to pocket something, at least hit the right ball. A foul costs more.
    if (best?.value ?? 0) <= 0 {
      for _ in 0..<(skill.ideas * 8) {
        consider(generator.fraction() * 2 * .pi, 0.3 + 0.5 * generator.fraction(), from: cueBall)
      }
    }
    return best.map { shoot($0.angle, $0.power, $0.spin, from: $0.place) }
  }

  /// All direct ways to pocket one of the player's balls.
  static func ideas(in view: PlayerView, from cueBall: Vector) -> [Idea] {
    var ideas: [Idea] = []
    for target in view.targets {
      guard let ball = view.balls[target] else { continue }
      for pocket in PoolTable.pockets {
        // A little inside the corners, where there is the most room.
        let goal =
          pocket.isInCorner
          ? pocket.centre + (Vector(0.5, 1) - pocket.centre) * Vector(0.05, 0.025) : pocket.centre
        let way = goal - ball
        let distance = way.size
        let direction = way / distance
        // The pockets in the middle cannot be reached along the cushion.
        guard pocket.isInCorner || abs(direction.x) > 0.55,
          isClear(from: ball, to: goal, in: view.balls, except: [0, target])
        else { continue }
        let contact = ball - direction * (2 * PoolTable.radius)
        guard PoolTable.isOnTable(contact) else { continue }
        var places = [cueBall]
        if view.placing != .none {
          // Straight behind the ball, which is the easiest shot.
          places = [0.12, 0.25, 0.45].map { contact - direction * $0 }
            .filter(view.canPlace)
        }
        for place in places {
          let path = contact - place
          let length = path.size
          let cut = length > 0 ? (path * direction).sum() / length : 1
          guard cut > 0.2, isClear(from: place, to: contact, in: view.balls, except: [0, target])
          else { continue }
          ideas.append(
            Idea(
              cueBall: place, angle: atan2(path.y, path.x), effort: length + distance / cut,
              ease: cut / (1 + length) / (0.3 + distance)))
        }
      }
    }
    return ideas
  }

  private static func isClear(
    from start: Vector, to end: Vector, in balls: PoolTable.Balls, except: Set<Int>
  ) -> Bool {
    let way = end - start
    let length = (way * way).sum()
    return balls.numbers.allSatisfy { number in
      guard !except.contains(number), let ball = balls[number], length > 0 else { return true }
      let along = min(1, max(0, ((ball - start) * way).sum() / length))
      return (ball - (start + way * along)).size > 2 * PoolTable.radius
    }
  }

  /// How good the position after a shot is. Above zero if it pockets one of the player's balls.
  private static func value(
    of shot: PoolTable.Shot, from place: Vector, in view: PlayerView, _ skill: Skill
  ) -> Double {
    func result(_ angle: Double) -> Double {
      var state = State(
        balls: view.balls, turn: view.turn, isBreak: false, placing: view.placing,
        solids: view.solids, players: view.players)
      state.balls[0] = place
      state.shoot(.init(angle: angle, power: shot.power, spin: shot.spin), from: state.balls)
      if let winner = state.winner { return winner == view.players.side(of: view.turn) ? 20 : -20 }
      if state.last?.foul != nil { return -3 }
      let own = state.last?.pocketed.count { view.targets.contains($0) } ?? 0
      guard state.turn == view.turn else { return -0.5 }
      guard skill.plans, let cueBall = state.balls[0] else { return Double(own) }
      let next = PoolRules.view(of: state, for: view.turn)
      return Double(own) + min(1, ideas(in: next, from: cueBall).map(\.ease).max() ?? 0)
    }
    guard skill.plans else { return result(shot.angle) }
    // Also a little off to either side, as the shot may be.
    return [-0.003, 0, 0.003].reduce(0) { $0 + result(shot.angle + $1) } / 3
  }
}
