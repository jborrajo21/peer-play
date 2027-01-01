import AirHockeyRules
import GameCore
import PeerKit
import SpriteKit
import SwiftUI

struct AirHockeyView: View {
  let match: AirHockeyMatch
  let opponent: String
  @State private var scene: AirHockeyScene
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.page) private var page

  init(match: AirHockeyMatch, opponent: String) {
    (self.match, self.opponent) = (match, opponent)
    _scene = State(initialValue: AirHockeyScene(match: match))
  }

  var body: some View {
    SpriteView(scene: scene, preferredFramesPerSecond: 120)
      .aspectRatio(0.5 / HockeyTable.depth, contentMode: .fit)
      .accessibilityElement()
      .accessibilityLabel("Table. Your side is at the bottom")
      .accessibilityIdentifier("table")
      .accessibilityAddTraits(.allowsDirectInteraction)
      .overlay { score.allowsHitTesting(false) }
      .playArea()
      .frame(maxHeight: .infinity)
      .onChange(of: colorScheme, initial: true) { scene.painter.paint(for: colorScheme) }
      .sensoryFeedback(.impact(weight: .light), trigger: match.hits)
      .onChange(of: match.score) { old, new in
        guard match.outcome == nil, old != new else { return }
        let mine = new[match.me] ?? 0
        AccessibilityNotification.Announcement(
          "You \(mine), \(opponent) \(new[match.me.other] ?? 0)"
        ).post()
      }
  }

  /// Large and faint beside the centre line, each on its player's side.
  private var score: some View {
    let (mine, theirs) = (match.score[match.me] ?? 0, match.score[match.me.other] ?? 0)
    return VStack(spacing: 12) {
      Text("\(theirs)").foregroundStyle(.palette(.opponent))
      Text("\(mine)").foregroundStyle(.palette(.accent))
    }
    .font(.system(size: 44 * page.scale, weight: .heavy, design: .rounded).monospacedDigit())
    .accessibilityElement()
    .accessibilityLabel("You \(mine) – \(theirs) \(opponent)")
    .accessibilityAddTraits(.isStaticText)
    .accessibilityIdentifier("score")
    .frame(maxWidth: .infinity, alignment: .trailing)
    .padding(.trailing, 20)
    #if DEBUG
      .overlay(alignment: .leading) {
        Text("Crossings: \(match.crossings)")
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.palette(.secondaryText))
        .padding(.leading, 12)
        .offset(y: 16)
        .accessibilityIdentifier("crossings")
      }
    #endif
  }
}

/// Draws the table and moves the paddle with the player's finger.
///
/// It shows both halves, with this player's at the bottom, and has the same size on every phone:
/// and SpriteKit fits it into the view.
final class AirHockeyScene: SKScene {
  static let unit = 1_000.0

  private(set) var painter = Painter()
  private let match: AirHockeyMatch
  private let puck = SKShapeNode(circleOfRadius: HockeyTable.puckRadius * unit)
  private let paddle = SKShapeNode(circleOfRadius: HockeyTable.paddleRadius * unit)
  private let opponentPaddle = SKShapeNode(circleOfRadius: HockeyTable.paddleRadius * unit)
  private var target: Vector
  private var lastUpdate: TimeInterval?

  init(match: AirHockeyMatch) {
    self.match = match
    target = match.table.paddle
    super.init(size: CGSize(width: Self.unit, height: 2 * HockeyTable.depth * Self.unit))
    scaleMode = .aspectFit
    painter.add(.table) { [weak self] in self?.backgroundColor = $0 }
    drawTable()
    painter.add(.puck) { [puck] in puck.fillColor = $0 }
    painter.add(.accent) { [paddle] in paddle.fillColor = $0 }
    painter.add(.opponent) { [opponentPaddle] in opponentPaddle.fillColor = $0 }
    for node in [puck, paddle, opponentPaddle] {
      node.strokeColor = .clear
      node.zPosition = 1
      addChild(node)
    }
  }

  required init?(coder: NSCoder) { nil }

  /// Table positions grow downwards, and scene positions upwards. The other half has negative `y`.
  static func scenePoint(_ position: Vector) -> CGPoint {
    CGPoint(x: position.x * unit, y: (HockeyTable.depth - position.y) * unit)
  }

  static func tablePosition(_ point: CGPoint) -> Vector {
    Vector(point.x / unit, HockeyTable.depth - point.y / unit)
  }

  override func didMove(to view: SKView) {
    // Time in the background must not count as play.
    lastUpdate = nil
  }

  override func update(_ currentTime: TimeInterval) {
    let sinceLast = lastUpdate.map { currentTime - $0 } ?? 0
    // After a break, such as a visit to another app, play goes on where it stopped.
    let elapsed = sinceLast > 0.1 ? 0 : sinceLast
    lastUpdate = currentTime
    match.advance(by: elapsed, paddleTo: target)
    paddle.position = Self.scenePoint(match.table.paddle)
    // News of the other paddle comes in steps, which this evens out.
    let shown = opponentPaddle.position
    let goal = Self.scenePoint(match.opponentPaddle)
    opponentPaddle.position = CGPoint(
      x: shown.x + (goal.x - shown.x) * 0.5, y: shown.y + (goal.y - shown.y) * 0.5)
    let position = match.visiblePuck
    puck.isHidden = position == nil
    if let position { puck.position = Self.scenePoint(position) }
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches) }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches) }

  private func follow(_ touches: Set<UITouch>) {
    guard let touch = touches.first else { return }
    target = Self.tablePosition(touch.location(in: self))
  }

  private func drawTable() {
    let (middle, centre) = (Self.unit / 2, size.height / 2)
    let line = SKShapeNode(rect: CGRect(x: 0, y: centre - 3, width: size.width, height: 6))
    let circle = SKShapeNode(circleOfRadius: 150)
    circle.position = CGPoint(x: middle, y: centre)
    let goalWidth = HockeyTable.goalWidth * Self.unit
    let goals = [0, size.height - 16].map { y in
      SKShapeNode(rect: CGRect(x: middle - goalWidth / 2, y: y, width: goalWidth, height: 16))
    }
    circle.lineWidth = 6
    painter.add(.line) { colour in
      line.fillColor = colour
      circle.strokeColor = colour
    }
    // Each goal has the colour of the player who defends it.
    painter.add(.accent) { [goal = goals[0]] in goal.fillColor = $0 }
    painter.add(.opponent) { [goal = goals[1]] in goal.fillColor = $0 }
    for node in [line] + goals { node.strokeColor = .clear }
    for node in [line, circle] + goals { addChild(node) }
    opponentPaddle.position = Self.scenePoint(match.opponentPaddle)
  }
}
