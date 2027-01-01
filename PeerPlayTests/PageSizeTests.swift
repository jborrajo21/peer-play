import Testing
import UIKit

@testable import PeerPlay

struct PageSizeTests {
  @Test("S25-04: every iPhone keeps the whole window and its sizes")
  func phones() {
    for size in [
      CGSize(width: 320, height: 500), CGSize(width: 375, height: 603),
      CGSize(width: 440, height: 860),
    ] {
      #expect(PageSize(window: size) == PageSize())
      #expect(PageSize(window: size).textSize == .xSmall)
    }
  }

  @Test("S25-04: on an iPad, the page fits the window and grows with it")
  func pads() {
    var last = PageSize()
    for size in [
      CGSize(width: 1133, height: 660), CGSize(width: 1194, height: 750),
      CGSize(width: 744, height: 1050), CGSize(width: 1032, height: 1290),
    ] {
      let page = PageSize(window: size)
      #expect(page.width! <= size.width && page.width! < size.height)
      #expect(page.scale > last.scale && page.scale <= 2)
      last = page
    }
  }

  @Test("S25-05: tilting means the same whichever way round the iPad is held")
  func turning() {
    // The device's right side is lower, seen from each side of it.
    func seen(_ orientation: UIInterfaceOrientation) -> [Double] {
      let (right, up) = ScreenTurn.onScreen(right: 1, up: 0, orientation)
      return [right, up]
    }
    #expect(seen(.portrait) == [1, 0])
    #expect(seen(.landscapeRight) == [0, 1])
    #expect(seen(.landscapeLeft) == [0, -1])
    #expect(seen(.portraitUpsideDown) == [-1, 0])
    // Its bottom is lower. With the top on the left, that is on the right of the picture.
    #expect(ScreenTurn.onScreen(right: 0, up: -1, .landscapeRight).right == 1)
    #expect(ScreenTurn.onScreen(right: 0, up: -1, .landscapeLeft).right == -1)
  }
}
