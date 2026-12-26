import ReactorRules
import SwiftUI
import Testing

@testable import PeerPlay

@Suite struct ReactorViewTests {
  @Test("S11-09: every colour has its own name, and pulses can be seen and heard")
  func coloursAndPulses() {
    let colours = SwitchColour.allCases
    #expect(colours.allSatisfy { !$0.title.isEmpty && UIImage(systemName: $0.symbolName) != nil })
    #expect(Set(colours.map(\.title)).count == colours.count)
    #expect(Set(colours.map(\.symbolName)).count == colours.count)
    #expect(Lamp.allCases.allSatisfy { !$0.title.isEmpty })
    #expect(Set(Lamp.allCases.map(\.title)).count == Lamp.allCases.count)
    #expect([Pulse.short, .long, .short].spoken == "Short, long, short")
    // The manual names colours too, so that no rule can be read only by its colour.
    for colour in colours {
      for condition in [SwitchCondition.several(colour), .none(colour), .position(2, colour)] {
        #expect(condition.text.contains(colour.rawValue))
      }
    }
  }
}
