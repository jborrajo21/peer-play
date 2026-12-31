import XCTest

/// The games to test: all of them, or only some, with `TEST_RUNNER_GAMES=scopa,poker` before
/// xcodebuild. Used by `scripts/validate.sh --games`.
func chosenGames(from all: [String]) -> [String] {
  guard let chosen = ProcessInfo.processInfo.environment["GAMES"], !chosen.isEmpty else {
    return all
  }
  return chosen.split(separator: ",").map(String.init).filter(all.contains)
}
