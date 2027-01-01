# PeerPlay specification

Seventeen games for two iPhones or iPads in the same room, some of them for up to four, with no internet, router, hotspot or mobile data. Fourteen of them can also be played against the computer. Playing twelve of them over the internet is built, but hidden for now.

Current stage: **34**

## 1. How this spec works

Each stage has a goal, fixed rules, and acceptance criteria. A criterion is one line with an ID and a kind:

| Kind | Proven by |
|---|---|
| `[auto]` | A test that passes with the ID in its name: `@Test("S3-02: ...")` or `func test_S3_02_...()` |
| `[gate]` | A check built into `scripts/validate.sh` |
| `[device]` | A person with two real iPhones, recorded in `docs/device-log.md` (date, models, iOS versions, result) |

### Validation command

```
scripts/validate.sh          # everything; decides whether the stage is done
scripts/validate.sh --fast   # gates and package tests only, for quick checks between edits
scripts/validate.sh --games connectFour   # every gate, but of the games' own tests only this game's
```

| Exit | Meaning | What to do |
|---|---|---|
| 0 | Current stage's automated part is done (with `--fast`: nothing broken) | Tick boxes, then finish the stage (rule 6) |
| 1 | Something is broken | Fix it before adding anything |
| 2 | Healthy, but criteria are unmet | Build the next unmet criterion |

It checks: formatting, compiler warnings as errors, forbidden APIs and imports, disabled tests, package tests, coverage (GameCore 90%, PeerKit 80%), simulator build, unit and UI tests, `Info.plist`, and a passing test for every `[auto]` criterion up to the current stage.

With `--games`, all shared package tests run, and of the shared screens the home page, starting a game and the design, but not pairing, reconnecting and online play. The coverage minimum applies to the rules of those games, and the `[auto]` criteria to the current stage. The owner decided not to test unchanged games again, so this is what decides whether a stage that adds a game is done, from Stage 19 on.

### Rules for a development loop

1. Run `scripts/validate.sh`. On exit 1, fix that first. On exit 2, take the first unmet criterion.
2. Write the test with its ID, see it fail, then make it pass.
3. Tick `[auto]` and `[gate]` boxes only after the full command passes. **Never tick a `[device]` box**; only a person can.
4. Never weaken a criterion, an expected number, a coverage minimum or the validator to get a pass. If one looks wrong, stop and report it.
5. Work on a branch named `stage-N`. Commit each time a criterion passes and the command does not exit 1.
6. **Finishing a stage:** when the command exits 0, tick the stage's `[auto]` and `[gate]` boxes, commit, push the branch and open a PR. A subagent reviews it. Fix the real problems, run the full command again, and merge only on exit 0. Then start the next branch by increasing `Current stage` by one. Do not wait for `[device]` checks.
   **Changes to a finished game** (decided by the owner): test only the games that were changed, also before merging, with `scripts/validate.sh --games`. A change to shared code needs the tests of the games that use it.
7. When the Stage 12 PR is merged, stop and list every unticked `[device]` check.
8. Record every decision the owner has not made in `Decisions.md`. Ask the owner only about large, urgent ones, and keep working on whatever does not depend on the answer.

Device checks queue up, and the validator lists them on every full run. Do the Stage 1 and 2 checks as early as possible: until then, nothing proves that the connection works on real phones, and every game depends on it. If one fails, fixing it comes before new work.

A stage is complete only when all its boxes are ticked, including `[device]`.

Example: `/loop Follow the loop rules in SPEC.md section 1. Stop when rule 7 says so.`

## 2. Constraints

- **Peer-to-peer Wi-Fi.** The Wi-Fi *switch* must be on, but the phone need not be joined to any network. In airplane mode, players turn Wi-Fi back on. With the Wi-Fi radio off, the app cannot connect and must say so.
- **Never needs** internet, a router, Personal Hotspot, an account or a server for two phones in the same room, or for playing alone. Only playing online (Stage 16) uses the internet, and a relay that the owner runs.
- **Network framework only.** Multipeer Connectivity is deprecated as of iOS 27.
- **iOS 17+**, iPhone in portrait, and iPad any way round (Stage 25). Swift 6 language mode. SwiftUI; SpriteKit for air hockey and tilt maze; Core Motion for tilt.
- **No third-party packages.**
- **Native iOS look:** standard controls, system fonts, light and dark mode. English only. The Home Screen name is PeerPlay.
- **Personal use:** installed from Xcode on the owner's phones with a free Apple account. Installs expire after 7 days, so reinstall before a round of device checks. No App Store or TestFlight work.
- **Two players**, or up to four in some games (from Stage 26 on). The host holds the true state. A modified host app could cheat; that is accepted.
- **Out of scope:** more than four players, finding strangers online, the real-time games online, Android, accounts, real money, reaction duel, hot/cold hunt.

## 3. Architecture

```
PeerPlay.xcodeproj       scheme PeerPlay; folder-synchronised groups, so new files need no project edits
PeerPlay/                app: menu, pairing, settings, one folder per game's screens
PeerPlayTests/           app unit tests
PeerPlayUITests/         UI tests
Packages/GameCore/       plain Swift: a GameCore target (shared types), plus one rules target per game
Packages/PeerKit/        discovery, connection, framing, sessions, reconnect; depends on GameCore
scripts/validate.sh
docs/device-log.md
```

- **GameCore** imports only Foundation and its own targets. Both packages also support macOS 14, so their tests run in seconds without a simulator.
- **Every package target** sets `.treatAllWarnings(as: .error)`. The app target sets `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`.

### Rules interface

```swift
protocol GameRules {
    associatedtype State: Codable
    associatedtype Move: Codable
    associatedtype PlayerView: Codable

    static func initial(seed: UInt64, firstPlayer: Player) -> State
    static func apply(_ move: Move, by player: Player, to state: inout State) throws
    static func view(of state: State, for player: Player) -> PlayerView
    static func outcome(of state: State) -> Outcome?
    static func advance(_ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64) -> Bool
}
```

`advance` lets the host pass time and supply fresh randomness, for clocks and poker deals. It runs only while connected.

The guest sends a `Move`; the host validates and applies it, then sends a fresh `PlayerView`. A rejected move leaves the state unchanged. Reconnecting means sending the latest view again.

### Who goes first

The host picks the first player at random for the first match, and the other player starts each rematch. The rules receive it as `firstPlayer`. It decides who plays white in chess, who deals first in poker and who gets the first puck in air hockey.

### Players and tallies

- Each phone has a player name, editable in settings, and a random player ID created on first launch. Both are exchanged in `hello`. The ID identifies an opponent, so changing a name keeps the tally.
- Each phone stores wins, losses and draws per opponent and per game, on that phone only.
- Only finished matches count. Quitting or losing the connection records nothing. Resigning in chess, or running out of time, is a loss.
- Tilt maze and Reactor are co-op and have no tally.

### Hidden information

- In games with secrets, the guest never receives the seed, generator state, deck order or `State`.
- **Leak test**, used wherever a criterion says "leak test": take pairs of states that differ only in what the guest must not know, encode the guest's view of each with sorted keys, and require identical bytes. Run it on at least 1,000 seeded positions.

### Determinism

- Randomness comes from `SplitMix64`, seeded by the caller. Rules never read the system generator, `hashValue` or the clock; time is passed in.
- `Set` and `Dictionary` order changes between launches. Never let it affect a generated result.
- **Golden test:** compare output for fixed seeds with values stored in the repo, since comparing two results within one process misses ordering bugs.

### Test support

- `FakeTransport`: an in-memory link with configurable delay and disconnects, so both players run in one test.
- The computer opponent (Stage 15) also plays over `FakeTransport`, in release builds too.
- Launch argument `-loopback`: the app runs a match against a scripted guest over `FakeTransport`. `-seed <n>` fixes the seed. UI tests use both. Debug builds only.
- Simulators do not prove peer-to-peer Wi-Fi works. Only `[device]` criteria do.

---

## Stage 0: Project skeleton

**Goal:** an app that launches, two packages, and a validator that runs all of it.

- [x] S0-01 [gate] The project, both packages and all test targets exist, build without warnings and pass formatting
- [x] S0-02 [gate] The built Info.plist has NSLocalNetworkUsageDescription, and NSBonjourServices contains _duogames._tcp
- [x] S0-03 [auto] UI test: the app launches to a menu listing all games, with those not built yet marked unavailable
- [x] S0-04 [auto] SplitMix64 with seed 0 gives E220A8397B1DCDAF, 6E789E6AA1B965F4, 06C45D188009454F as its first outputs
- [x] S0-05 [auto] A seeded shuffle of 52 items matches a golden value and contains every item once

## Stage 1: Connection and pairing

**Goal:** two phones find each other and exchange messages securely.

- `NWListener` on the host, `NWBrowser` then `NWConnection` on the guest. Set `includePeerToPeer = true` on all three. TCP with `noDelay`.
- The host shows a 6-digit code. Both sides derive a TLS pre-shared key from it. This prevents joining by accident; it does not stop a determined attacker.
- Frame: 4-byte big-endian length, then a JSON `Envelope`. Maximum body 256 KiB.
- `Envelope`: `protocolVersion`, `sessionID`, `sequence`, `kind` (hello, start, move, snapshot, event, ping, pong, bye), `payload`.
- Automated TLS tests connect to a localhost port directly, without Bonjour, so they need no permission prompt.

- [x] S1-01 [auto] Every envelope kind survives encoding and decoding unchanged
- [x] S1-02 [auto] The decoder gives the same messages when a stream arrives whole, one byte at a time, or in random chunks
- [x] S1-03 [auto] A length above 256 KiB is rejected before its body is read, and the connection closes
- [x] S1-04 [auto] Malformed JSON closes the connection with a typed error and does not crash
- [x] S1-05 [auto] A different protocolVersion produces the "update the app" state on both sides
- [x] S1-06 [auto] Over localhost TLS, the correct code connects and a wrong code fails within 5 seconds with a wrong-code error
- [x] S1-07 [auto] Over localhost TLS, 1,000 pings return in order, and median and worst round-trip times are reported
- [x] S1-08 [auto] Listener, browser and connection parameters all have includePeerToPeer and noDelay set
- [x] S1-09 [auto] UI test: with permission denied (simulated), the pairing screen shows instructions and a Settings button, and no spinner
- [x] S1-10 [auto] UI test: with Wi-Fi unavailable (simulated), the pairing screen tells the player to switch Wi-Fi on
- [ ] S1-11 [device] Two iPhones joined to no Wi-Fi network, with mobile data off, pair within 15 seconds in 10 of 10 attempts
- [ ] S1-12 [device] The same two iPhones pair in airplane mode with Wi-Fi switched back on
- [ ] S1-13 [device] 1,000 pings between the phones arrive in order with a median under 100 ms; median and worst are logged
- [ ] S1-14 [device] Denying the real local network permission shows the instructions, and allowing it in Settings then works

## Stage 2: Sessions and reconnect

**Goal:** a match survives locks, calls and relaunches. This is the riskiest part of the project, so do its device checks early.

- The host saves its state to disk after each applied move, before sending the new view.
- The guest reconnects with the same `sessionID` and receives a snapshot. A move not confirmed by a view is not resent automatically.
- While disconnected, show "Waiting for other player" and pause timers. Auto-lock is off during a match.
- These tests use a tiny counter game that lives in the test target.

- [x] S2-01 [auto] Host and guest play a complete counter game over FakeTransport and finish with matching views
- [x] S2-02 [auto] Illegal and out-of-turn guest moves are rejected, and the host state is unchanged
- [x] S2-03 [auto] Dropping the link at each message index in turn, then reconnecting, always ends in the same final state as no drop
- [x] S2-04 [auto] A duplicated or old sequence number is never applied twice
- [x] S2-05 [auto] A reconnect with an unknown sessionID is refused
- [x] S2-06 [auto] A host recreated from its saved file resumes with an identical state
- [x] S2-07 [auto] A corrupt or older-format save file is discarded with a message and does not crash
- [x] S2-08 [auto] Match timers do not advance while disconnected
- [x] S2-09 [auto] UI test: a dropped link shows "Waiting for other player" and clears on reconnect
- [x] S2-10 [auto] Auto-lock is disabled when a match starts and restored when it ends
- [x] S2-14 [auto] Player name and ID are exchanged on connecting, and the ID survives a relaunch and a name change
- [x] S2-15 [auto] The first player is random for the first match under an injected generator, and alternates on every rematch
- [x] S2-16 [auto] A finished match is tallied once on each phone, even after a reconnect or host relaunch, and a quit match is not tallied
- [x] S2-17 [auto] Tallies are kept separately per opponent and per game, and survive a relaunch
- [ ] S2-11 [device] Locking either phone for 30 seconds recovers without restarting the app; test each phone
- [ ] S2-12 [device] Force-quitting the host app and reopening it resumes the match
- [ ] S2-13 [device] An incoming call, and Low Power Mode, each leave the match recoverable

## Stage 3: Battleships

**Goal:** the first complete game, and the template for turn-based games.

- 10x10 grid. Ships of 5, 4, 3, 3 and 2. Ships may touch but not overlap. A hit, including one that sinks a ship, gives another shot; a miss passes the turn.
- Moves: `placeFleet`, `fire(x, y)`. The guest sees its own fleet and the results of its shots.

- [x] S3-01 [auto] Placement rejects overlapping, off-board, missing and wrongly sized ships
- [x] S3-02 [auto] Firing out of turn, twice at one cell, off the board or before both fleets are placed is rejected
- [x] S3-03 [auto] Hit, miss and sunk are reported correctly, and sinking the last ship ends the game with the right winner
- [x] S3-09 [auto] The same player shoots again after a hit or a sinking, and the turn passes after a miss
- [x] S3-10 [auto] UI test: finishing a match updates the tally shown for that opponent
- [x] S3-04 [auto] Leak test: the guest's view is identical for host fleets that differ only in cells not yet hit
- [x] S3-05 [auto] 1,000 random seeded games all finish with exactly one winner
- [x] S3-06 [auto] Over FakeTransport, a match and a rematch both finish with a disconnect in the middle of each
- [x] S3-07 [auto] UI test: place a fleet, win a match and start a rematch in loopback mode
- [ ] S3-08 [device] Two people finish a match and a rematch offline, locking one phone in the middle of each

## Stage 4: Checkers

**Goal:** English draughts, plus the `BoardView` that chess reuses.

- 8x8. Captures are mandatory, and any legal capture may be chosen. Multi-jumps must be completed. A piece reaching the last row becomes a king and its turn ends.
- A player with no legal move loses. 80 consecutive half-moves without a capture or a man moving is a draw.
- Move: `move(path)`, listing every square visited. A full multi-jump counts as one move.

- [x] S4-01 [auto] Move counts from the start at depths 1 to 5 are 7, 49, 302, 1469 and 7361
- [x] S4-02 [auto] Skipping an available capture or stopping a multi-jump early is rejected
- [x] S4-03 [auto] A man that captures into the last row is crowned and cannot continue jumping
- [x] S4-04 [auto] Capturing every piece, having no legal move, and the 80 half-move rule each end the game correctly
- [x] S4-05 [auto] BoardView maps taps to the correct squares in both orientations, and each player's pieces start at the bottom
- [x] S4-06 [auto] UI test: selecting a piece highlights exactly its legal destinations, and a move can be made by tapping
- [ ] S4-07 [device] Two people finish a match offline

## Stage 5: Chess

**Goal:** full legal chess with clocks.

- **Write our own move generator.** ChessKit 0.9.0 was tested for this spec and fails: it gives 8,982 positions at depth 3 instead of 8,902, because pawns can double-step over a piece.
- Moves: `move(from, to, promotion?)`, `offerDraw`, `acceptDraw`, `resign`. State: position, move list, clocks, draw offer.
- Untimed, 5-minute and 10-minute games. The host's clock is the real one; both pause on disconnect.
- Threefold repetition, the 50-move rule and insufficient material are automatic draws.

- [x] S5-01 [auto] Move counts from the start at depths 1 to 4 are 20, 400, 8902 and 197281
- [x] S5-02 [auto] From r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - counts at depths 1 to 3 are 48, 2039 and 97862
- [x] S5-03 [auto] Castling is rejected out of, through and into check, and after the king or that rook has moved
- [x] S5-04 [auto] En passant works only on the next move, and is rejected when it exposes the king
- [x] S5-05 [auto] Promotion requires a choice and works for queen, rook, bishop and knight
- [x] S5-06 [auto] Checkmate, stalemate, threefold repetition, 50-move and insufficient-material positions each end correctly
- [x] S5-07 [auto] A draw offer can be accepted only by the opponent, and lapses when the opponent moves
- [x] S5-08 [auto] With an injected clock, time runs only for the side to move, reaching zero loses, and disconnecting pauses it
- [x] S5-09 [auto] After a disconnect and after a host relaunch, position, turn and clocks match the values before
- [x] S5-10 [auto] PGN export of three stored games matches the expected files exactly
- [x] S5-11 [auto] UI test: play a short checkmate that includes a promotion in loopback mode
- [ ] S5-12 [device] Two people play a 5-minute game offline with one phone locked midway, and the clocks resume correctly

## Stage 6: Liar's dice

**Goal:** hidden dice with a dramatic reveal.

- Five dice each. Ones are not wild. A higher bid has a larger count, or the same count and a higher face.
- When a bid is called, the bidder is safe if the actual count is at least the bid. The loser removes one die and starts the next round.
- Shake or tap to roll. Dice are covered unless held. Haptic on reveal.

- [x] S6-01 [auto] Every bid pair is accepted or rejected as the rule above says, checked exhaustively for 10 dice
- [x] S6-02 [auto] A bid that is exactly met, exceeded or missed costs the correct player a die
- [x] S6-03 [auto] Calling before any bid, bidding out of turn, and faces outside 1 to 6 are rejected
- [x] S6-04 [auto] A player with no dice loses, and 10,000 random seeded matches all finish
- [x] S6-05 [auto] Leak test: host dice affect the guest's view only once the round is revealed
- [x] S6-06 [auto] UI test: dice are hidden until held, and a match reaches elimination in loopback mode
- [ ] S6-07 [device] Two people finish a match offline, and both phones vibrate on reveal

## Stage 7: Crazy Eights

**Goal:** a card game, plus the `Card`, `Deck` and hand view that poker reuses. Do not use Uno's name or card designs.

- Standard 52 cards, 7 each. Play a card matching the suit or rank. An eight is always legal and names the next suit.
- A player may draw one card per turn, then plays or passes. Passing without drawing is allowed only when no card can be drawn.
- An empty draw pile is refilled by shuffling the discards except the top one. If the first discard is an eight, it is reshuffled in.
- Emptying your hand wins. If both players pass in a row with nothing to draw, the smaller hand wins; equal hands draw.

- [x] S7-01 [auto] Legality of every card against every top card and active suit matches the rule above
- [x] S7-02 [auto] An eight requires a chosen suit, and other cards reject one
- [x] S7-03 [auto] Refilling keeps the top discard in place, and drawing and passing follow the rules above
- [x] S7-04 [auto] 10,000 random seeded games finish, with all 52 cards present exactly once after every move
- [x] S7-05 [auto] Leak test: the guest sees the host's card count, but not the host's cards or the draw order
- [x] S7-06 [auto] UI test: finish a match that includes an eight and a draw in loopback mode
- [ ] S7-07 [device] Two people finish a match offline

## Stage 8: Poker

**Goal:** heads-up no-limit Texas Hold'em with play chips. No purchases or prizes.

- 1,000 chips each. Blinds of 10 and 20 double every 10 hands. Play until one player has everything.
- The dealer posts the small blind, acts first before the flop and last afterwards. The button alternates.
- Unmatched chips are returned. An odd chip in a split pot goes to the non-dealer.
- An all-in below the minimum raise does not reopen betting.
- Every hand ends with both players’ cards turned over, also after a fold. Requested by the owner.
- **The host supplies a fresh system-random seed for each hand** from outside the rules. The guest never receives it and cannot supply one.

- [x] S8-01 [auto] All 2598960 five-card hands classify as 40 straight flushes, 624 fours, 3744 full houses, 5108 flushes, 10200 straights, 54912 threes, 123552 two pairs, 1098240 pairs and 1302540 high cards
- [x] S8-02 [auto] Best five of seven agrees with trying all 21 combinations on 100,000 seeded deals
- [x] S8-03 [auto] Ace-low straights, kickers, split pots and odd chips are decided correctly
- [x] S8-04 [auto] Posting blinds, acting order and button movement are correct before and after the flop
- [x] S8-05 [auto] Minimum raises, short all-ins, returned chips and blinds larger than a stack are handled correctly
- [x] S8-06 [auto] 10,000 random seeded matches finish, with exactly 2,000 chips in play after every action
- [x] S8-07 [auto] Leak test: host cards, undealt cards and the seed never affect the guest's view before the hand is over, and undealt cards and the seed not even then
- [x] S8-08 [auto] Consecutive hands use different seeds, and no message to the guest contains a seed
- [x] S8-09 [auto] UI test: play a hand to showdown and a hand ending in a fold in loopback mode
- [ ] S8-10 [device] Two people play 10 hands offline, and the blinds rise on hand 11

## Stage 9: Air hockey

**Goal:** real-time play across two screens, plus the handoff code that tilt maze reuses.

- The phones lie top edge to top edge, each showing half the table. **The phone showing the puck simulates it.** Positions are never streamed.
- Leaving the shared edge sends one `Handoff(id, x, vx, vy)`. `x` runs 0 to 1 along the edge, and velocity is in table widths per second. The receiver uses `x' = 1 - x`, `vx' = -vx`, `vy' = -vy`.
- The phone that owns the puck reports goals; the host keeps score. First to 7. After a disconnect, the puck resets to the centre and the score stays.
- Every iPhone uses the same logical play area, letterboxed.

- [x] S9-01 [auto] Applying the handoff transform twice returns the original position and velocity
- [x] S9-02 [auto] Duplicate and old handoff IDs are ignored
- [x] S9-03 [auto] Over FakeTransport with 0 to 200 ms delay, after 200 crossings exactly one puck exists, and never two at any step
- [x] S9-04 [auto] At maximum puck and paddle speed, 10,000 seeded collisions never pass through a paddle or wall
- [x] S9-05 [auto] Each goal scores once for the correct player, and the seventh ends the match
- [x] S9-06 [auto] A disconnect at any moment, including during a handoff, leaves one centred puck and the same score
- [x] S9-07 [auto] The logical play area is the same size on the smallest and largest supported iPhone
- [ ] S9-08 [device] Two iPhones of different sizes make 200 crossings with no lost or duplicated puck, counted by an on-screen debug counter
- [ ] S9-09 [device] Two people finish a match on phones of different sizes, swap phones, and finish another

## Stage 10: Tilt maze

**Goal:** a co-op marble maze across both phones, built on the stage 9 handoff.

- The marble passes through gates on the shared edge. Keys on one phone open gates on the other. Reaching the exit wins for both.
- Tilt uses Core Motion gravity, relative to how the phone is held at the start.
- Both mazes come from one seed and a generator version. Nothing here is secret.

- [x] S10-01 [auto] 1,000 seeds all give levels that a solver completes, respecting key order
- [x] S10-02 [auto] In every one of those levels the marble must cross between phones at least twice and collect at least one key on each
- [x] S10-03 [auto] Fixed seeds match stored golden levels
- [x] S10-04 [auto] After calibrating at any pitch from 0 to 80 degrees, holding still gives no movement, and a 10 degree tilt moves the marble the right way
- [x] S10-05 [auto] A disconnect returns the marble to its last crossing point and keeps the collected keys
- [x] S10-06 [auto] The marble never passes through a wall in 10,000 seeded steps at maximum tilt
- [ ] S10-07 [device] Two people finish three levels offline, at least one sitting and one standing

## Stage 11: Reactor

**Goal:** a co-op talking game. One player operates a failing submarine reactor; the other reads the manual.

- **Do not copy** *Keep Talking and Nobody Explodes*: original name, puzzles, text and art. No bomb theme, because the game suits flights.
- The operator's phone hosts. It sees the timer, strikes and modules, but not the rules. The expert sees only the manual. Roles swap each round.
- Players choose one of three levels before a round.
- **Two seeds.** `manualSeed` generates the rules and goes to the expert's phone. `moduleSeed` generates the module state and never leaves the host, because one shared seed would reveal the answers to the expert's phone.
- Three minutes, three modules and three strikes at level 1. Levels 2 and 3 have more modules, less time and longer rule lists.
- On disconnect, the timer pauses and the modules are hidden.

| Module | How it works |
|---|---|
| Switchboard | Five coloured switches. The first manual rule that matches gives the pattern. |
| Pulse | The operator describes a vibration pattern; the expert converts it to a number. |
| Level | The manual gives an angle from the serial number. The operator holds it for two seconds. |
| Two-key | Both press within 500 ms of each other. The host corrects for delay using ping times. |

- [x] S11-01 [auto] 10,000 seed pairs at each of the three levels give exactly one valid solution per module
- [x] S11-02 [auto] Fixed manual seeds match stored golden manuals, and a different generator version is refused at start
- [x] S11-03 [auto] Leak test: module state and moduleSeed never affect anything sent to the expert
- [x] S11-04 [auto] The operator screen's data contains no manual rules
- [x] S11-05 [auto] A wrong answer adds one strike; the third strike or zero time loses; solving every module wins
- [x] S11-06 [auto] Level accepts the target angle within 3 degrees held for 2 seconds, and resets if the angle leaves that range
- [x] S11-07 [auto] With simulated delay of 0 to 200 ms each way, Two-key accepts presses 400 ms apart and rejects presses 600 ms apart
- [x] S11-08 [auto] Disconnecting pauses the timer and hides the modules until reconnected
- [x] S11-09 [auto] Every colour used has a text label or pattern, and Pulse has a visual alternative
- [x] S11-10 [auto] UI test: win one round, lose one round, and see the roles swap in loopback mode
- [ ] S11-11 [device] Two people who have never seen the game finish the tutorial with no help from anyone else
- [ ] S11-12 [device] Two people play one round in each role offline, using all four modules

## Stage 12: Visual design

**Goal:** every game looks like a popular minimalist game app, in light and dark mode. Requested by the owner after seeing the first games.

- **Shared style:** one set of colours, spacing and controls for all games. The play area is centred and as large as the screen allows, with little empty space around it.
- **Chess pieces:** large, solid and flat, in the style of chess.com. The artwork is our own, because theirs is copyrighted.
- **Top right buttons:** "Drop connection" (debug builds only) and "Share the game" are icon buttons in the navigation bar, not links in the page.
- **Chess moves:** the list is collapsed by default and opens with a tap.
- **Chess premove:** during the opponent's turn, a player can plan one move. It is played at once if it is legal after the opponent's move, and dropped if not. Any tap on the board cancels it. The other phone never learns of it.
- **Chess colours:** our own board colours, not those of chess.com.
- **Air hockey:** each phone shows the whole table with both players, its own side at the bottom. This replaces the half table of Stage 9. The phone with the puck still decides where it is; positions are sent only to show them.
- **Home page:** the player's name is shown at the top, and changed there. This replaces the settings screen, which held nothing else.
- **Battleships:** ships are drawn as ships instead of blocks, and hit marks are centred in their squares.

- [x] S12-01 [auto] UI test: in every game, the main play area is centred horizontally within 2 points and nothing covers it
- [x] S12-02 [auto] UI test: boards and grids are at least 92% of the screen width on the smallest and largest supported iPhone
- [x] S12-03 [auto] Chess pieces fill at least 80% of their square's height, except pawns, which fill at least 65%
- [x] S12-04 [auto] UI test: "Drop connection" and "Share the game" are buttons in the navigation bar's top right, and appear nowhere else
- [x] S12-05 [auto] UI test: the chess move list is hidden at first, and a tap shows and hides it
- [x] S12-06 [auto] Every colour in the shared style has a light and a dark value, and text and pieces reach 4.5:1 and 3:1 contrast in both
- [x] S12-07 [auto] Ships are drawn as one hull across all their squares in both directions, and hit marks are centred within 1 point
- [x] S12-08 [auto] UI test: every game screen is captured in light and dark mode, and at the largest text size no control is cut off
- [x] S12-10 [auto] Each phone shows the other player's paddle and the puck where they are on the other phone, with one puck at most, and shown positions never change the game
- [x] S12-11 [auto] UI test: the name is changed on the home page without opening another screen, and is kept after a relaunch
- [x] S12-12 [auto] In 200 random games, every reply that can become legal can be planned, and a planned move is played only if it is legal
- [x] S12-13 [auto] UI test: a planned chess move is shown, played after the opponent's move, replaced by another, cancelled with a tap, and dropped if it is not legal
- [x] S12-14 [auto] UI test: the chess board stays in the same place when the first move is made and when a draw is offered
- [ ] S12-09 [device] The owner looks at every game on a real iPhone in light and dark mode and accepts the design

## Stage 13: Ping pong

**Goal:** a tenth game: quick table tennis on the whole-table screen that air hockey uses. Requested by the owner.

- Each phone shows the whole table from above, its own side at the bottom. Drag to move the bat; it follows the finger.
- **The phone the ball is flying towards decides what happens to it**, so a hit is judged where the player sees it. A hit sends the ball back as one numbered handoff.
- Hitting off-centre or with a moving bat changes the angle. The ball gets a little faster with every hit, up to a limit.
- The ball bounces once, on the receiver's side, and can only be hit after that. Missing it gives the other player the point.
- Rules: first to 11, two points ahead. Each player serves twice in a row, and from 10-10 once. The server starts by hitting the ball.
- After a disconnect the point is played again and the score stays.

- [x] S13-01 [auto] Over 10,000 seeded rallies, every return by a bat inside its area lands on the other half, and the ball never passes through a bat it touches
- [x] S13-02 [auto] Serves change after two points, and after every point from 10-10; a match ends at 11 or more with two points ahead
- [x] S13-03 [auto] Over FakeTransport with 0 to 200 ms delay, through 200 hits exactly one phone decides the ball at every step, and each point counts once
- [x] S13-04 [auto] A disconnect at any moment replays the point with the same score and server
- [x] S13-05 [auto] Each phone shows the other player's bat and the ball where they are on the other phone, and shown positions never change the game
- [x] S13-06 [auto] The table has the same proportions on the smallest and largest supported iPhone, and fills at least 92% of the width
- [x] S13-07 [auto] UI test: serve, win a point and lose a point in loopback mode
- [ ] S13-08 [device] Two people finish a match offline, and both agree that hits and misses look right

## Stage 14: Looking back in chess

**Goal:** what players know from chess.com: go back through the moves, see who has taken what, and review the game. Requested by the owner.

- **Arrows** beside the "Moves" button show earlier positions, during and after a game. The clocks keep running. Nothing can be played in an earlier position: a tap on the board, or a new move, returns to the game.
- **Material tally** beside each name: the pieces that player has taken, and "+3" for the one who is ahead. Pawn 1, knight and bishop 3, rook 5, queen 9.
- **Game review**, offered when a game ends: how good each move was, the better move, a graph of who was ahead, and the accuracy of both players.
- **Our own small engine** judges the moves on the phone, because the app never uses the internet. It looks at a fixed number of positions, so both phones show the same review.
- A move is judged by how much of the chance to win it gives away: under 2% is excellent, 5% good, 10% an inaccuracy, 20% a mistake, and more is a blunder. Moves of well-known openings are "book" and not judged.
- **Great and brilliant** moves are rare, and found from the advantage alone. Both are the best move when every other move gives away at least 20% of the chance to win, and another move looks better at first glance. A brilliant move even looks like a blunder at first glance, as a sacrifice does. Moves that leave the player behind never count.
- The review stays open when the other player starts a new game or leaves. It tells when a new game is waiting.

- [x] S14-01 [auto] UI test: the arrows show earlier positions during and after a game, the board stays in place, nothing can be played there, and a tap or a new move returns to the game
- [x] S14-02 [auto] In 200 random games, every earlier position and the number of pieces taken by then are as they were
- [x] S14-03 [auto] The tally is right after captures, en passant and promotion, and only the player who is ahead has a number
- [x] S14-04 [auto] The engine's move counts are those of S5-01 and S5-02, and it knows the same moves as the game in 200 random games
- [x] S14-05 [auto] The engine finds checkmate in one and two moves and wins undefended pieces, for both colours, and never looks at more positions than allowed
- [x] S14-06 [auto] The review tells good moves from bad ones, names a better move, judges draws and openings correctly, can be cancelled, and is the same on both phones
- [x] S14-07 [auto] UI test: the tally appears for both players after captures
- [x] S14-08 [auto] UI test: a finished game can be reviewed move by move, and the review stays open when the other player starts a new game
- [x] S14-10 [auto] In famous games, only the queen sacrifice of the Opera Game is brilliant, great moves are rare, and taking back or an obvious checkmate is neither
- [ ] S14-09 [device] On a real iPhone, the review of a game of about 40 moves each takes less than 30 seconds, and the owner accepts how it looks

## Stage 15: Playing alone

**Goal:** play the games against the computer, without a second phone. Requested by the owner, who also decided that Tilt maze and Reactor stay for two people.

- **Three levels:** easy, medium and hard. Each level is an opponent of its own, with its own results.
- **The computer cannot cheat.** It gets the same `PlayerView` as a person on another phone, and its moves go through the same rules. In air hockey and ping pong it moves its paddle at a limited speed, notices things late and misjudges them.
- It thinks away from the main thread, and at a limited number of positions, so the app never waits for it.
- A solo game uses no network. It is saved like any other, in a place of its own, so it never replaces a session with another phone.
- Tapping one of these games on the home page asks for the level, and starts it. It also offers to continue a saved game. Quitting returns to the home page.

- [x] S15-01 [auto] In whole games between levels, the computer only makes allowed moves, and every game ends
- [x] S15-02 [auto] In every game with turns, medium wins more often than easy, and hard more often than medium
- [x] S15-03 [auto] In air hockey and ping pong, the computer stays below its top speed, never keeps the puck for 10 seconds, sometimes misses, and wins more at harder levels
- [x] S15-04 [auto] The computer answers in all these games, stops while the app is in the background, and a finished game counts for its level only
- [x] S15-05 [auto] A solo game goes on after closing the app or a pause, and never touches a saved session with another phone
- [x] S15-06 [auto] Exactly Tilt maze and Reactor are left out, and the identity of each level never changes
- [x] S15-07 [auto] UI test: choose a level and a game, get an answer, close the app and continue, quit, and start every game
- [ ] S15-08 [device] The owner plays each game and finds the three levels fair and different, and the computer never makes the app stutter

## Stage 16: Playing online

**Goal:** the games without real-time play with a friend anywhere, over any internet connection. Requested by the owner, who then asked to hide it from the home page for now.

- **How players meet:** one hosts and sends a code of 12 characters, and the other types it. There are no accounts, and strangers cannot be found.
- **Relay:** a small Cloudflare Worker (`relay/`) that passes messages between the two phones in a room. It stores nothing. The owner runs it, see `docs/relay.md`.
- **Encryption:** the room's name and the key both come from the code, through a deliberately slow function. Each connection has its own keys, and messages are numbered. The relay cannot read, change, repeat or swap them.
- **Everything else is as before:** the same sessions, saved games, results and reconnecting. The host holds the state.
- Air hockey, ping pong, tilt maze and Reactor are not offered online.
- The relay's address is a build setting that is not in the repository. Without it, the page says that this copy cannot play online.

- [x] S16-01 [auto] Codes survive small letters, spaces and dashes, wrong ones are refused, and a code always gives the same room and key
- [x] S16-02 [auto] Through a relay, 1,000 messages arrive in order in both directions, and the relay never sees their content
- [x] S16-03 [auto] Changed, repeated, missing, swapped, returned and older messages are refused, and another code never meets
- [x] S16-04 [auto] A game survives lost connections right after a move and a restart of the app, whichever phone comes back first, and every move counts once
- [x] S16-05 [auto] Exactly the games without real-time play are offered online
- [x] S16-06 [auto] No relay, an unreachable one and a silent one each give a clear message, within 15 seconds
- [x] S16-07 [auto] In 3,000 random steps, the relay's own rules (`relay/room.js`) do the same as those in the tests
- [x] S16-08 [auto] UI test: host shows a code to send; join with a code, play, and carry on after the connection breaks
- [ ] S16-09 [device] Two phones on different networks finish a game through the deployed relay, and carry on after one changes from Wi-Fi to mobile data

## Stage 17: Blackjack

**Goal:** blackjack between two players, without a bank. Requested by the owner.

- Both get two cards from one freshly shuffled deck, and play their hands **at the same time**: hit, stand, or double.
- Pictures count 10, and an ace 11 or 1. The hand closest to 21 wins the round. Above 21 loses. If both are above 21, or equal, nobody gets a point. 21 with the first two cards is a blackjack, and beats any other 21.
- **Points:** a round is worth 1 point, 1 more for each player who doubled, and 1 more if the winner has a blackjack. The first player with 7 points wins. There are no bets or chips.
- Doubling takes exactly one more card, and is possible only with the first two.
- **Hidden until both are done:** all of the other player's cards but the first, how many there are, and whether they doubled. So waiting brings no advantage. Then all cards turn over.
- As in poker, the host supplies a fresh system-random seed for each round.
- It can also be played against the computer, and online once that is no longer hidden.

- [x] S17-01 [auto] Hands are worth the right total, with aces, soft hands and blackjacks
- [x] S17-02 [auto] Wins, ties, busts, blackjacks and doubling give the right points, the seventh point ends the match, and other moves are refused
- [x] S17-03 [auto] 10,000 random seeded matches finish, always with all 52 cards accounted for
- [x] S17-04 [auto] Leak test: hidden cards, their number, doubling, undealt cards and the seed never affect the other player's view before the result
- [x] S17-05 [auto] The computer only makes allowed moves, and wins more at harder levels
- [x] S17-06 [auto] A match and a rematch finish over a link that breaks
- [x] S17-07 [auto] UI test: play a whole match in loopback mode
- [ ] S17-08 [device] Two people finish a match offline

## Stage 18: Scopa

**Goal:** the Italian card game scopa between two players. Requested by the owner.

- The Italian deck: 40 cards in coins, cups, swords and clubs, with the values 1 to 7, jack 8, knight 9 and king 10. A small number in the corner helps with adding up.
- Four cards lie on the table, and both players get three. They take turns playing one, and get three more when both hands are empty, until the deck is used up.
- **Taking:** a card takes one card of the same value, or else several that add up to it. A card that can take must take, and if there is an equal card, a sum is not allowed. The player chooses if there are several ways.
- **Playing:** tap a card in the hand and what it takes on the table, in any order. Once the choice is complete, it is played. A card that takes nothing is put down with a tap on the table. Tapped cards move up a little. Taps that lead to no allowed move do nothing, and the game neither asks nor gives hints.
- The cards are drawn like those from Naples, with as many coins, cups, swords or clubs as they are worth, and a jack, a knight on a horse and a king.
- **Scopa:** clearing the table gives a point, except with the last card of a round. What is left at the end goes to whoever took last.
- **Points after a round:** one each for more cards, more coins, the 7 of coins, and the better primiera (the best card of each suit, where a 7 counts 21, a 6 18, an ace 16, a 5 15, a 4 14, a 3 13, a 2 12 and a picture 10). A tie gives no point. Without a card of every suit there is no primiera.
- The result of a round shows the cards that count for each primiera, with a gap for a suit that a player has not taken.
- The first player with 11 points after a round wins. If both have the same number, they play another round.
- **Hidden:** the other player's hand and the undealt cards. The host supplies a fresh system-random seed for each round.
- It can also be played against the computer, and online once that is no longer hidden.

- [x] S18-01 [auto] The deck is right, and a card takes exactly what the rules allow
- [x] S18-02 [auto] Taking is compulsory, scopas count except with the last card, hands are dealt again, and other moves are refused
- [x] S18-03 [auto] Cards, coins, the 7 of coins, the primiera and scopas give the right points, and a match ends at 11 unless it is a tie
- [x] S18-04 [auto] 10,000 random seeded matches finish, always with all 40 cards accounted for
- [x] S18-05 [auto] Leak test: the other player's hand, undealt cards and the seed never affect a player's view
- [x] S18-06 [auto] The computer only makes allowed moves, and wins more at harder levels
- [x] S18-07 [auto] A match and a rematch finish over a link that breaks
- [x] S18-08 [auto] UI test: play a whole round in loopback mode, see its points, and start the next one
- [x] S18-10 [auto] Taps make every allowed move and no other, in any order, and can be taken back
- [x] S18-11 [auto] The primiera cards are the best one of each suit, and the result of a round shows them for both players
- [ ] S18-09 [device] Two people finish a match offline

## Stage 19: Connect Four

**Goal:** the classic game with falling discs, between two players or against the computer. Requested by the owner.

- Seven columns and six rows. Players take turns dropping a disc, which lands on top of the others in its column.
- Four or more in a row wins, across, up or diagonally. A full grid without that is a draw.
- Tap anywhere in a column to drop a disc. Tapping a full column does nothing.
- Red discs have a ring and yellow ones do not, so that colour is not the only difference. The last disc has a dot, and the winning ones get a white outline.
- Nothing is hidden, and nothing is random but who starts.

- [x] S19-01 [auto] Discs land on top of each other, other moves are refused, and damaged saved games are not opened
- [x] S19-02 [auto] Four in a row wins in every direction, and a full grid is a draw
- [x] S19-03 [auto] 10,000 random seeded games finish, and the winner is always the one with four in a row
- [x] S19-04 [auto] The computer only makes allowed moves, sees a win or a threat at medium and hard, and wins more at harder levels
- [x] S19-05 [auto] A match and a rematch finish over a link that breaks, and against the computer at each level
- [x] S19-06 [auto] UI test: win a game in loopback mode and play again; a full column does nothing
- [ ] S19-07 [device] Two people finish a match offline

## Stage 20: Dots and Boxes

**Goal:** the pen-and-paper game, between two players or against the computer. Requested by the owner.

- 6 by 6 dots, so 25 boxes. Players take turns drawing a line between two dots next to each other.
- Whoever draws the fourth side of a box gets it, and draws again. One line can finish two boxes.
- When all lines are drawn, whoever has more boxes wins. With 25 boxes there is no draw.
- Tap between two dots to draw a line. The whole board can be tapped, and the nearest line counts. Tapping one that is there does nothing.
- The player's own boxes have a check mark and the other ones the first letter of that player's name, so that colour is not the only difference. The last line has its own colour.
- Nothing is hidden, and nothing is random but who starts.

- [x] S20-01 [auto] 60 lines surround 25 boxes, each a side of the right ones, and damaged lines and saved games are refused
- [x] S20-02 [auto] The fourth side gives the box and another turn, one line can give two boxes, and other moves are refused
- [x] S20-03 [auto] 10,000 random seeded games end with every box taken and the right winner
- [x] S20-04 [auto] The computer only makes allowed moves, gives nothing away at medium and hard while there is another way, and wins more at harder levels
- [x] S20-05 [auto] A match and a rematch finish over a link that breaks, and against the computer at each level
- [x] S20-06 [auto] UI test: draw lines, take a box and go again; play a whole game in loopback mode
- [ ] S20-07 [device] Two people finish a match offline

## Stage 21: Dominoes

**Goal:** the draw game with a double-six set, between two players or against the computer. Requested by the owner.

- 28 dominoes from 0-0 to 6-6. Both players get seven, and the others are the pile.
- Players take turns adding a domino to an end of the row that shows the same number. If none fits, they draw until one does. With an empty pile, they pass.
- A round ends when a hand is empty or nobody can go on. Whoever has fewer pips left gets the difference in points. With equal pips nobody does.
- The first player with 50 points after a round wins. Players take turns starting a round, with any domino.
- **Playing:** tap a domino to play it. If it fits at both ends, it moves up and waits for a tap near the end where it should go. Taps that lead to no allowed move do nothing, and there are no hints.
- The row starts in the middle and winds to fit the screen. Doubles lie across.
- **Hidden:** the other hand and the pile. The host supplies a fresh system-random seed for each round.

- [x] S21-01 [auto] The set and the deal are right, dominoes only fit where numbers match, and damaged saved games are not opened
- [x] S21-02 [auto] Drawing and passing are possible only when nothing fits
- [x] S21-03 [auto] An empty hand or a blocked row ends the round, with the right points, and a match ends at 50
- [x] S21-04 [auto] 10,000 random seeded matches finish, always with all 28 dominoes accounted for
- [x] S21-05 [auto] Leak test: the other hand, the pile and the seed never affect a player's view
- [x] S21-06 [auto] The computer only makes allowed moves, remembers what the other player could not play, and wins more at harder levels
- [x] S21-07 [auto] A match and a rematch finish over a link that breaks, and the computer plays at each level
- [x] S21-08 [auto] Taps make every allowed move and no other, and can be taken back
- [x] S21-09 [auto] In 2,000 random rows, neighbours touch, nothing overlaps, and all fits the width
- [x] S21-10 [auto] UI test: play a whole round in loopback mode, see its result, and start the next one
- [ ] S21-11 [device] Two people finish a match offline

## Stage 22: 8-ball pool

**Goal:** 8-ball on a table with real movement, between two players or against the computer. Requested by the owner.

- **Table:** twice as long as wide, with six pockets. Balls pass on their speed, slow down on the cloth and bounce off the cushions. There was no spin until Stage 23.
- **Aiming:** tap to aim at a place, or drag anywhere to turn the aim. A line shows the first ball that will be hit and where it goes. Pull the bar next to the table down and let go to shoot. Going back up cancels.
- **Break:** from behind the line. The cue ball can be moved there with a finger. Pocketing a ball on the break gives another shot, but no group. If the 8 goes in, it comes back.
- **Groups:** the first ball pocketed after the break, without a foul, gives its player the solids (1 to 7) or the stripes (9 to 15). Pocketing an own ball gives another shot.
- **Fouls:** the cue ball goes in, nothing is hit, the wrong ball is hit first (the 8 only once all own balls are gone), or nothing goes in and no ball reaches a cushion after the hit. The other player may then put the cue ball anywhere.
- **The 8:** pocketing it after all own balls wins. Too early, or with a foul, it loses.
- The host works out every shot. Both phones show the same one, and the next shot or the result comes only when the balls lie still.

- [x] S22-01 [auto] Balls pass on their speed, bounce off cushions and fall into every pocket, and the aiming line is right
- [x] S22-02 [auto] In 3,000 random shots, no ball gets lost, leaves the table or lies in another one
- [x] S22-03 [auto] The rack is right, and the first ball pocketed after the break decides the groups
- [x] S22-04 [auto] Each foul is noticed and gives the other player the cue ball, and moves that are not allowed are refused
- [x] S22-05 [auto] The 8 wins or loses the match when it should, and comes back after the break
- [x] S22-06 [auto] 1,000 random seeded matches finish, always in a possible position, and damaged saved games are not opened
- [x] S22-07 [auto] The computer only makes allowed moves, decides quickly, and wins more at harder levels
- [x] S22-08 [auto] A match and a rematch finish over a link that breaks, and the computer answers at each level
- [x] S22-09 [auto] UI test: aim, place the cue ball, cancel a shot, shoot, and go on after the other player in loopback mode
- [ ] S22-10 [device] Two people finish a match offline

## Stage 23: Spin in pool

**Goal:** the player chooses where the cue hits the ball. Requested by the owner.

- A small cue ball next to the table shows the point. Tapping it opens a large one over the table, on which the point can be dragged. A touch next to it closes it. After each shot, the point is back in the middle.
- **Above the middle:** the cue ball rolls on after it hits a ball. **Below:** it comes back. The harder the shot and the shorter the way, the more.
- **Left or right:** the cue ball leaves a cushion further to that side. The harder it meets the cushion, the more.
- In the middle, everything is as before. Spin never changes the direction of the shot or of the ball that is hit, so the aiming line points the right way. It does change how far the cue ball rolls: a soft shot with back spin can stop before it reaches a ball, as on a real table.
- The computer uses it at the hard level.

- [x] S23-01 [auto] Top spin sends the cue ball on, back spin brings it back, side spin turns its way off a cushion, and the ball that is hit goes the same way
- [x] S23-02 [auto] In 3,000 random shots with spin, no ball gets lost, spin from outside the ball is refused, and shots saved without spin still open
- [x] S23-03 [auto] UI test: open the large ball, move the point, close it, shoot, and find the point in the middle again
- [ ] S23-04 [device] The owner accepts how spin feels

## Stage 24: Wavelength

**Goal:** a talking game for two who play together: one knows a place between two opposites, and the other finds it from a clue. Requested by the owner.

- A match has 8 rounds, and the players take turns as the guide. The guide picks one of two scales, such as Cheap – Expensive, then sees the target on the dial and says a clue out loud.
- The other player turns the needle and locks it in. Then both see the target.
- The dial goes from 0 to 100. Up to 3 from the middle of the target brings 4 points, up to 9 brings 3, up to 15 brings 2, and anything else nothing.
- Both win with 18 points or more together. There is no tally, as in the other games that are played together.
- It needs two phones. It cannot be played against the computer, which would not understand a clue, nor online, where the players do not hear each other.

- [x] S24-01 [auto] Points for every distance at the edge of a zone, and 60 different scales
- [x] S24-02 [auto] Only the guide picks a scale, only the other player guesses, once, and the next round waits for both
- [x] S24-03 [auto] The view of the player who guesses is the same for any target until the guess
- [x] S24-04 [auto] 2,000 random matches end after 8 rounds with the right result, and damaged data is refused
- [x] S24-05 [auto] A match and a rematch finish over a link that breaks
- [x] S24-06 [auto] UI test: a whole match in both roles, in which the player who guesses does not see the target
- [ ] S24-07 [device] The owner plays a match on two iPhones and accepts the scales and the number of points to win

## Stage 25: iPad

**Goal:** PeerPlay fills an iPad's screen and plays with iPhones and other iPads. Requested by the owner.

- Each game stands in a column in the middle, whose width follows the height of the window. Text, cards and buttons grow with it. In a window as narrow as a phone, and on every iPhone, all is as before.
- An iPad can be held any way round. The real-time tables and the maze take all the height there is.
- Lists, such as the home page, do not get wider than is easy to read.
- Tilting is measured from the top of the picture, not of the iPad.
- iPads cannot vibrate, so in Reactor a lamp shows the pulse there.
- Texts say "device" instead of "phone".
- The code is typed on the page. In an alert, Join did nothing on an iPad with iPadOS 17.

- [x] S25-01 [auto] UI test: on the smallest and the largest iPad, upright and sideways, every game is in the middle, below the bar and fits without scrolling (Reactor's modules may scroll)
- [x] S25-02 [auto] UI test: in both directions, boards take at least 45% of the window's shorter side, and every button and slider is inside the window
- [x] S25-03 [auto] UI test: the home page's rows stay narrow, and the questions for the level and for quitting work on an iPad
- [x] S25-04 [auto] Every iPhone keeps its sizes, and on an iPad the page fits the window and grows with it
- [x] S25-05 [auto] Tilting means the same whichever way round the iPad is held
- [x] S25-07 [auto] UI test: a guest picks a host, types the code on the page, and the app starts to connect; anything but six digits cannot be sent
- [ ] S25-06 [device] An iPad and an iPhone finish a match offline, Tilt Maze and Reactor's Level work with the iPad upright and sideways, and an iPad with iPadOS 17 joins with a code

## Stage 26: A table for four, and Liar’s Dice

**Goal:** up to four devices play together. Liar’s Dice is the first game for it. Requested by the owner, who also asked for suggestions and for "Play with others".

- One device hosts, and each guest connects to it with the same code. The list of games appears as soon as one guest is there, so for two nothing changes. Until a match starts, others can still join. Whoever comes too late is told so, except during Air Hockey and Ping Pong, when the host cannot be found.
- Everyone has a seat, in the order in which they came. Turns go round the table in that order, and in a rematch the next player begins.
- The list shows only games for as many players as there are, and none is greyed out. The host starts one. A guest’s tap shows everyone "Suggested by" and the name, and a second tap takes it back.
- When someone’s connection drops, everyone waits for them. The host can go on without them. When a guest leaves, the match ends and the others stay together. When the host leaves, it is over for all.
- Results are kept between two only.
- Liar’s Dice: whoever has no dice left is out and the turn passes them by. The last one with dice wins. Whoever lost a die begins the next round, or the next player if it was their last.
- The code is typed in a small window again, as the owner asked, but not in an alert, whose button may have been the problem on iPadOS 17.
- The computer does not take seats at a table. Alone, there is still one opponent.

- [ ] S26-01 [auto] Liar’s Dice: bids go round the table past those without dice, and the last bidder or the caller loses a die
- [ ] S26-02 [auto] 2,000 random matches of 3 and 4 end with one winner, no view tells the dice of others, and damaged data is refused
- [ ] S26-03 [auto] Up to four join with the same code and learn names and seats. Another one, or one who comes during a match, is told that there is no seat
- [ ] S26-04 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S26-05 [auto] Everyone waits for a missing guest, who gets the same seat back, also after the app was closed, and a host that was closed finds all guests again
- [ ] S26-06 [auto] When a guest leaves, the others stay together in new seats, and the host can go on without a missing one
- [ ] S26-07 [auto] Only games for as many players can start, and results are kept between two only
- [ ] S26-08 [auto] Everyone sees what a guest suggests and who it was, until it is taken back or a match starts
- [ ] S26-09 [auto] UI test: whole matches of Liar’s Dice for 3 as the host and for 4 as a guest
- [ ] S26-10 [device] Three devices finish a match of Liar’s Dice offline, one of them leaves and comes back, and an iPad with iPadOS 17 joins through the small window

## Stage 27: Scopa for three and four

**Goal:** Scopa at the table of Stage 26. Requested by the owner.

- Three play for themselves. Four play in pairs: partners sit opposite, so the first and the third who came play against the second and the fourth. Partners do not see each other’s hands.
- A pair puts the cards it takes together, and counts its points and scopas together.
- Everyone gets three cards at a time, so all 40 are dealt evenly.
- Cards, coins and the primiera each give a point to the side with more than every other side. If two have the most, nobody gets it.
- The side with 11 points after a round and more than any other wins, as with two.

- [ ] S27-01 [auto] Three: turns, hands and the points of a round are right, also when two share the most, and a tie goes on
- [ ] S27-02 [auto] Four: a pair shares cards, scopas and points, and wins together
- [ ] S27-03 [auto] 2,000 random matches of 3 and 4 finish with every side winning some, no view tells other hands or the deck, and damaged saves are refused
- [ ] S27-04 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S27-05 [auto] UI test: a round of three as the host and of two pairs as a guest, with everyone’s result
- [ ] S27-06 [device] Three play a match of Scopa on their own devices and accept how it looks

## Stage 28: Crazy Eights for three and four

**Goal:** Crazy Eights at the table of Stage 26. Requested by the owner.

- The rules are those for two. Turns go round the table, and three or four players get five cards each instead of seven.
- The first with no cards left wins. If nobody can play or draw any more, whoever has the fewest cards wins, or several together.

- [ ] S28-01 [auto] Turns go round, the match ends with the right winners, also when everyone is stuck, and everything that is refused for two is refused for more
- [ ] S28-02 [auto] 2,000 random matches of 3 and 4 finish with all 52 cards, nobody’s view tells other hands or the draw pile, and damaged saves are refused
- [ ] S28-03 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S28-04 [auto] UI test: whole matches of three as the host and of four as a guest
- [ ] S28-05 [device] Three play a match on their own devices and accept how it looks

## Stage 29: Blackjack for three and four

**Goal:** Blackjack at the table of Stage 26. Requested by the owner.

- All play at the same time against each other, and still without a bank. Everyone sees the first card of each of the others until all are done.
- The best hand wins the round. It gets a point, one more for a blackjack, and one more for each player who doubled. If the best hands are worth the same, nobody gets anything.
- The first with seven points wins, as with two.

- [ ] S29-01 [auto] The right player wins the right number of points, and only once everyone is done
- [ ] S29-02 [auto] 2,000 random matches of 3 and 4 finish with one whole deck, nobody learns more than the first cards before the end of a round, and damaged saves are refused
- [ ] S29-03 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S29-04 [auto] UI test: a round of three as the host and of four as a guest, with everyone’s cards at the end
- [ ] S29-05 [device] Three play a match on their own devices and accept how it looks

## Stage 30: Dominoes for three and four

**Goal:** Dominoes at the table of Stage 26. Requested by the owner.

- Everyone gets seven dominoes. Three play for themselves and draw from the seven that are left.
- Four have all 28, so nobody draws: whoever is stuck passes. They play in pairs, with partners opposite as in Scopa.
- Whoever has no dominoes left wins the round for their side, which gets the pips of all the others’ hands. The partner’s do not count.
- If nobody can go on, the side with the fewest pips wins, and gets the difference to each other side. If two sides have the fewest, nobody gets points.
- The first side with 100 points wins. With two it is 50, as before.

- [ ] S30-01 [auto] Three: turns, drawing, passing and the points of a round are right
- [ ] S30-02 [auto] Four: no pile, and a pair wins rounds and the match together
- [ ] S30-03 [auto] 2,000 random matches of 3 and 4 finish with all 28 dominoes, no view tells other hands or the pile, and damaged saves are refused
- [ ] S30-04 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S30-05 [auto] UI test: a round of three as the host and of two pairs as a guest
- [ ] S30-06 [device] Four play a match on their own devices and accept how it looks

## Stage 31: Poker for three and four

**Goal:** Texas Hold’em at the table of Stage 26. Requested by the owner.

- Everyone starts with 1,000 chips. The button, the blinds and the turns go round the table. Once only two have chips, the button has the small blind, as with two.
- Whoever is all in for less than the others can win only as much from each of them. The rest of the pot goes to the best of the others.
- An all-in for less than a full raise does not let those who have already acted raise again.
- Whoever has no chips left is out and watches. The last one with chips wins.
- At the end of a hand everyone’s cards turn over, as with two.

- [ ] S31-01 [auto] Three and four: blinds, the button and the turns are right, and whoever has folded is skipped
- [ ] S31-02 [auto] Side pots, split pots, odd chips and short all-ins are right
- [ ] S31-03 [auto] Whoever has no chips gets no cards, the button skips them, and the last one with chips wins
- [ ] S31-04 [auto] 2,000 random matches of 3 and 4 finish with all chips, every pot matches a count chip by chip, no view tells other hands or the deck, and damaged saves are refused
- [ ] S31-05 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S31-06 [auto] UI test: a showdown of three as the host and a fold of four as a guest
- [ ] S31-07 [device] Three play a match on their own devices and accept how it looks

## Stage 32: Wavelength for three and four

**Goal:** Wavelength at the table of Stage 26, still with everyone on one team. Requested by the owner.

- The guide picks a scale and says a clue, as with two. The others talk about it aloud, and the next player sets the needle and locks it in.
- The guide goes round the table. Four play 8 rounds and three play 9, so that everyone is the guide as often.
- All win together with 18 points, or 20 after 9 rounds.

- [ ] S32-01 [auto] Only the guide sees the target and picks a scale, only the next player guesses, and the guide goes round the table
- [ ] S32-02 [auto] 2,000 random matches of 3 and 4 end after the right number of rounds with the right result, and damaged saves are refused
- [ ] S32-03 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S32-04 [auto] UI test: a player of three is the guide, sets the needle and watches, and sees the target only when they should
- [ ] S32-05 [device] Three play a match on their own devices and enjoy talking about the clues

## Stage 33: Dots and Boxes for three and four

**Goal:** Dots and Boxes at the table of Stage 26. Requested by the owner.

- Everyone plays for themselves, and has a colour and the first letter of their name in their boxes. Your own are always blue with a check mark.
- Three or four play on a larger board: 7 by 7 dots, so 36 boxes and 84 lines. With two it stays as it is.
- Whoever has the most boxes at the end wins. If several have the most, they win together.

- [ ] S33-01 [auto] The larger board has 84 lines around 36 boxes, each a side of the right ones, and two still play on 25
- [ ] S33-02 [auto] Turns go round the table, and a box gives another turn
- [ ] S33-03 [auto] 2,000 random games of 3 and 4 end with every box taken and the right winners, and damaged saves are refused
- [ ] S33-04 [auto] A match and a rematch of 3 and 4 finish over links that break
- [ ] S33-05 [auto] All four colours have enough contrast in light and dark, also next to the last line
- [ ] S33-06 [auto] UI test: whole games of three as the host and of four as a guest
- [ ] S33-07 [device] Three play a match on their own devices and hit the lines they want

## Stage 34: Pool, two against two

**Goal:** 8-ball at the table of Stage 26, for four in pairs. Requested by the owner.

- Partners sit opposite, as in Scopa. They share the solids or the stripes, and win or lose with the 8 together.
- Turns go round the table, so the pairs take turns and so do the players of a pair. Whoever pockets an own ball goes on alone.
- After a foul, the next player puts the cue ball anywhere. All other rules are those for two.
- There is no game for three.

- [ ] S34-01 [auto] Turns go round the table, a pair shares its group, and the 8 wins or loses for both
- [ ] S34-02 [auto] 300 random matches of four finish, always in a possible position, and damaged saves are refused
- [ ] S34-03 [auto] A match and a rematch between two pairs finish over links that break
- [ ] S34-04 [auto] UI test: four shots go round the table, and Pool is there for four but not for three
- [ ] S34-05 [device] Four finish a match on their own devices
- [ ] S34-06 [auto] UI test: every game for four fits with four players, also on the smallest iPhone and iPad
