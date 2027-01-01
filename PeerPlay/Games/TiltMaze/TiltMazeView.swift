import CoreMotion
import GameCore
import PeerKit
import SpriteKit
import SwiftUI
import TiltMazeRules

struct TiltMazeView: View {
  let match: TiltMazeMatch
  let opponent: String
  @State private var scene: TiltMazeScene?
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    VStack(spacing: 6) {
      if let scene {
        // The maze touches the top, where the other phone lies.
        SpriteView(scene: scene, preferredFramesPerSecond: 120)
          .aspectRatio(1 / MarbleBoard.depth, contentMode: .fit)
          .accessibilityElement()
          .accessibilityLabel("Your half of the maze")
          .accessibilityIdentifier("maze")
          .playArea()
          .onChange(of: colorScheme, initial: true) { scene.painter.paint(for: colorScheme) }
      } else {
        ProgressView()
      }
      Text(hint)
        .font(.headline)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
        .padding(.horizontal, Spacing.text)
        .layoutPriority(-1)
        .accessibilityIdentifier("hint")
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Set level position", systemImage: "level") { scene?.calibrate() }
          .accessibilityHint("Hold the device comfortably first")
      }
    }
    .task(id: match.level == nil) {
      if match.level != nil, scene == nil { scene = TiltMazeScene(match: match) }
    }
    .onChange(of: match.keys) { old, new in scene?.update(keys: new) }
    .onChange(of: hint) { _, hint in
      if match.outcome == nil { AccessibilityNotification.Announcement(hint).post() }
    }
    .sensoryFeedback(.success, trigger: match.keys)
    .sensoryFeedback(.impact, trigger: match.crossings)
  }

  private var hint: String {
    if match.outcome != nil { return "You found the exit" }
    guard match.hasMarble else { return "The marble is on \(opponent)’s device" }
    if !match.keys.contains(match.me) { return "Tilt to roll. The key opens \(opponent)’s gate" }
    if !match.keys.contains(match.me.other) {
      return "Your gate needs the key on \(opponent)’s device"
    }
    return "Both gates are open. Find the exit"
  }
}

/// Draws one half of the maze, and reads how the phone is tilted.
///
/// The scene has the same size on every phone, and SpriteKit fits it into the view.
final class TiltMazeScene: SKScene {
  private static let unit = 1_000.0

  private(set) var painter = Painter()
  private let match: TiltMazeMatch
  private let motion = CMMotionManager()
  private var tilt: Tilt?
  /// Which way round the picture was when `tilt` was measured.
  private var turn = UIInterfaceOrientation.portrait
  /// Used where there is no motion sensor, as in the simulator.
  private var dragStart: CGPoint?
  private var dragged = Vector.zero
  private var lastUpdate: TimeInterval?
  private let marble = SKShapeNode(circleOfRadius: MarbleBoard.marbleRadius * unit)
  private var key = SKNode()
  private var gate = SKNode()

  init(match: TiltMazeMatch) {
    self.match = match
    super.init(size: CGSize(width: Self.unit, height: MarbleBoard.depth * Self.unit))
    scaleMode = .aspectFit
    painter.add(.table) { [weak self] in self?.backgroundColor = $0 }
    drawMaze()
    painter.add(.accent) { [marble] in marble.fillColor = $0 }
    marble.strokeColor = .clear
    marble.zPosition = 2
    addChild(marble)
    update(keys: match.keys)
  }

  required init?(coder: NSCoder) { nil }

  /// Takes the way the phone is held now as level.
  func calibrate() { tilt = nil }

  func update(keys: Set<Player>) {
    key.isHidden = keys.contains(match.me)
    gate.isHidden = keys.contains(match.me.other)
  }

  override func didMove(to view: SKView) {
    lastUpdate = nil
    if motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
      motion.deviceMotionUpdateInterval = 1 / 100
      motion.startDeviceMotionUpdates()
    }
  }

  override func willMove(from view: SKView) { motion.stopDeviceMotionUpdates() }

  override func update(_ currentTime: TimeInterval) {
    let sinceLast = lastUpdate.map { currentTime - $0 } ?? 0
    // After a break, such as a visit to another app, play goes on where it stopped.
    let elapsed = sinceLast > 0.1 ? 0 : sinceLast
    lastUpdate = currentTime
    match.advance(by: elapsed, acceleration: push)
    marble.isHidden = match.board?.marble == nil
    if let position = match.board?.marble?.position { marble.position = Self.point(position) }
  }

  private var push: Vector {
    guard let gravity = motion.deviceMotion?.gravity else { return dragged }
    let now = ScreenTurn.now
    if now != turn {
      // Level was measured from another edge, which would push the marble.
      (tilt, turn) = (nil, now)
    }
    let (right, up) = ScreenTurn.onScreen(right: gravity.x, up: gravity.y, now)
    let direction = SIMD3(right, up, gravity.z)
    let tilt = tilt ?? Tilt(calibratedAt: direction)
    self.tilt = tilt
    return tilt.acceleration(for: direction)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    dragStart = touches.first?.location(in: self)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard !motion.isDeviceMotionAvailable, let start = dragStart,
      let point = touches.first?.location(in: self)
    else { return }
    let limit = Vector(repeating: Tilt.maximumAcceleration)
    dragged = (Vector(point.x - start.x, start.y - point.y) / 100)
      .clamped(lowerBound: -limit, upperBound: limit)
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { dragged = .zero }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    dragged = .zero
  }

  // MARK: Drawing

  /// Maze positions grow downwards, and scene positions upwards.
  private static func point(_ position: Vector) -> CGPoint {
    CGPoint(x: position.x * unit, y: (MarbleBoard.depth - position.y) * unit)
  }

  private func drawMaze() {
    guard let board = match.board else { return }
    let gateWall = MarbleBoard.wall(of: board.half.gate)
    for wall in board.walls where wall != gateWall {
      addChild(rectangle(wall, .wall))
    }
    gate = rectangle(gateWall, .gate)
    gate.zPosition = 1
    addChild(gate)
    key = symbol("key.fill", .gate, at: board.half.key)
    addChild(key)
    if let exit = board.exit {
      addChild(symbol("flag.checkered", .exit, at: exit))
    }
  }

  private func rectangle(_ wall: MarbleBoard.Wall, _ palette: Palette) -> SKShapeNode {
    let (low, high) = (Self.point(wall.low), Self.point(wall.high))
    let node = SKShapeNode(
      rect: CGRect(x: low.x, y: high.y, width: high.x - low.x, height: low.y - high.y),
      cornerRadius: 8)
    painter.add(palette) { node.fillColor = $0 }
    node.strokeColor = .clear
    return node
  }

  private func symbol(_ name: String, _ palette: Palette, at cell: MazeHalf.Cell) -> SKNode {
    let configuration = UIImage.SymbolConfiguration(pointSize: 80, weight: .bold)
    let node = SKSpriteNode()
    painter.add(palette) { colour in
      guard
        let image = UIImage(systemName: name, withConfiguration: configuration)?
          .withTintColor(colour, renderingMode: .alwaysOriginal)
      else { return }
      // Drawing it keeps the colour, which SpriteKit drops from symbols.
      let drawn = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
      node.texture = SKTexture(image: drawn)
      node.size = image.size
    }
    node.position = Self.point(MarbleBoard.centre(of: cell))
    return node
  }
}
