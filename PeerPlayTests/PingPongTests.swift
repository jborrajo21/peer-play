import PingPongRules
import SpriteKit
import Testing

@testable import PeerKit
@testable import PeerPlay

@MainActor @Suite struct PingPongViewTests {
  @Test("S13-06: the table has the same proportions on the smallest and largest iPhone")
  func playArea() {
    // iPhone SE and iPhone 17 Pro Max, whole screens and what is left beside the bars.
    let sizes = [(375.0, 667.0), (440, 956), (375, 603), (440, 800)]
    let depth = PingPongTable.depth
    for (width, height) in sizes {
      let match = PingPongMatch(
        id: UUID(), firstPlayer: .host, me: .host,
        channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
      let scene = PingPongScene(match: match)
      let view = SKView(frame: CGRect(x: 0, y: 0, width: width, height: height))
      view.presentScene(scene)
      #expect(scene.size == CGSize(width: 1_000, height: 2_000 * depth))

      // All four corners are on the screen, in the same proportions.
      let corners = [-depth, depth].flatMap { [Vector(0, $0), Vector(1, $0)] }
      let points = corners.map { view.convert(PingPongScene.scenePoint($0), from: scene) }
      #expect(points.allSatisfy { view.bounds.insetBy(dx: -0.5, dy: -0.5).contains($0) })
      let scale = points[1].x - points[0].x
      #expect(abs((points[2].y - points[0].y) / scale - 2 * depth) < 0.001)
      #expect(scale / width >= 0.92)

      // A touch lands on the table position under it.
      for (corner, point) in zip(corners, points) {
        let position = PingPongScene.tablePosition(view.convert(point, to: scene))
        #expect(PingPongTable.distance(position, corner) < 0.002)
      }
    }
  }
}
