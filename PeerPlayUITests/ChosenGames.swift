import XCTest

/// The games to test: all of them, or only some, with `TEST_RUNNER_GAMES=scopa,poker` before
/// xcodebuild. Used by `scripts/validate.sh --games`, which checks the names.
///
/// `all` may leave out a game that the test is not about. Then there is nothing to do for it.
func chosenGames(from all: [String]) -> [String] {
  guard let chosen = ProcessInfo.processInfo.environment["GAMES"], !chosen.isEmpty else {
    return all
  }
  return chosen.split(separator: ",").map(String.init).filter(all.contains)
}
