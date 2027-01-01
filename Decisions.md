# Decisions

Choices made without the owner's explicit answer. Change any of them by editing SPEC.md or asking.

## In the spec, before building

| Area | Decision | Why |
|---|---|---|
| Chess | Write our own move generator instead of using ChessKit | ChessKit 0.9.0 gives 8,982 positions at depth 3; the correct number is 8,902 |
| Packages | No third-party packages | Nothing else needs one |
| Reactor | Two seeds, one for the manual and one for the modules | One shared seed would give the expert's phone the answers |
| Pairing | 6-digit code | Short enough to read aloud; only prevents accidental joins |
| Connection | 10 of 10 pairings within 15 seconds; median ping under 100 ms | The plan gave no pass marks |
| Battleships | Fleet of 5, 4, 3, 3 and 2; ships may touch | Common rules |
| Checkers | Draw after 80 half-moves without a capture or a man moving | The plan gave no number |
| Chess | Threefold repetition, 50-move rule and insufficient material are automatic draws | No claim button needed |
| Liar's dice | The loser of a round starts the next one | Common rule |
| Crazy Eights | 7 cards each; if both players are stuck, the smaller hand wins | The plan did not cover it |
| Poker | 1,000 chips each, blinds of 10 and 20; odd chip to the non-dealer | The plan did not give amounts |
| Poker after a fold | The opponent’s cards are turned over then too, not only at a showdown | The owner asked for it at the end of the round. In real poker they stay hidden |
| Reactor | Level module accepts 3 degrees either side | The plan gave no tolerance |
| Tallies | Opponents are recognised by a random ID, not by name; co-op games have no tally | A name change keeps the history |
| Quality | Coverage minimums: GameCore 90%, PeerKit 80% | Rules are easy to cover; networking is harder |

## Stage 0

| Area | Decision | Why |
|---|---|---|
| Randomness | Our own shuffle and range code, not the Swift standard library's | The library's algorithms may differ between iOS versions, so two phones could disagree |
| Bundle ID | `io.github.jborrajo21.PeerPlay` | Follows the public repo name; change it before first installing on a phone if you prefer another |
| Signing | The team ID goes in `Config/Local.xcconfig`, which Git ignores | The repo is public. You need to create this file before installing on a phone |

## Stage 1

| Area | Decision | Why |
|---|---|---|
| Wi-Fi switch | Being off is inferred, and shown as advice that never blocks pairing | iOS has no API for the switch. Needs checking on a real phone |
| Encryption | TLS 1.2 with a pre-shared key | Network framework supports shared keys only through TLS 1.2 cipher suites |
| Ping test | A "Test the connection" button on the connected screen | You need it to do check S1-13 |
| Timeout | Joining gives up after 15 seconds | Matches the limit in S1-11 |
| Validator | The disabled-test check scans only test folders | SwiftUI has an unrelated `.disabled` modifier |

## Stage 2

| Area | Decision | Why |
|---|---|---|
| Resuming | After a relaunch, the menu offers "Resume with (name)" instead of resuming by itself | The other player may not be there |
| Rematch | Either player can start one, without the other confirming | Quick; both are in the same room |
| Quitting a match | Either player returns both to the menu, and stays connected | Avoids pairing again |
| Disconnect screen | Covers the whole game | Nobody gets free thinking time, in every game |
| Names | Up to 20 characters; starts as the phone's name | iOS reports only "iPhone" as the name, so set yours in Settings |
| Saved session | Includes the pairing code, so phones can reconnect without typing it again | It is only useful to someone nearby during that session |
| Lost phones | A ping every 2 seconds, and a disconnect after about 6 seconds of silence | A suspended app can keep its connection looking alive |
| Clocks | At most half a second passes per tick, and clocks are saved every 5 seconds | Time spent suspended is not charged, and force-quitting refunds little |
| Different versions | Phones whose lists of games differ both say "Update the app" | Otherwise the host could start a game the guest does not have |

## Stage 3

| Area | Decision | Why |
|---|---|---|
| Placing ships | Starts with a random layout; drag to move, tap to turn, or shuffle | Quickest way to start |
| Effects | Vibration and animated marks, no sound | Works in a quiet cabin; sound can be added later |
| Menu check | S0-03's test now expects finished games to be available | The criterion described Stage 0, before any game existed |

## Stage 4

| Area | Decision | Why |
|---|---|---|
| Moving | Tap a piece, then each square it visits | Makes the route of a multi-jump clear |
| Colours | The host plays the light pieces | The first player alternates instead of the colours |

## Stage 5

| Area | Decision | Why |
|---|---|---|
| Choosing the time | The host picks it on the first screen of each game | The clock starts for white as soon as it is chosen |
| Draw offers | One at a time; still open after your own move, and declined when the opponent moves | Prevents repeated offers |
| Running out of time | Always a loss, even if the opponent could not have won | Simpler than the official rule, which makes that a draw |
| Lost connection | The clock stops once the loss is noticed, which can take about 8 seconds | Those seconds are not given back, so a player short of time should not lock their phone |
| PGN | Shared through the share sheet after a game | Saves to Files or sends to any app |

## Stage 6

| Area | Decision | Why |
|---|---|---|
| Between rounds | Both players must roll before the next round starts | Gives both time to see the dice |
| VoiceOver | An action reads your dice aloud | Holding the screen is awkward with VoiceOver. Use headphones |

## Stage 7

| Area | Decision | Why |
|---|---|---|
| Drawing | Allowed even when a card could be played | The spec only limits it to one card per turn |
| Hand | Cards lie in sorted rows, not a fan | Every card stays readable and easy to tap, even with many cards |
| Suit to follow | Always written under the top card | After an eight, the card itself does not show it |

## Stage 8

| Area | Decision | Why |
|---|---|---|
| Showdown | Both hands are shown | Simpler than letting the loser hide theirs, and settles arguments |
| Folding | Only when there is something to call | Prevents giving up a hand that could be checked for free |
| Between hands | Both players must tap "Next hand" | Gives both time to see the result |
| First hand | The player who goes first has the button | The button acts first before the flop |
| Odd chips | Cannot happen, because every pot is matched | The rule is still there, and tested on its own |
| Raising an all-in player | Not possible | Nobody could answer the raise |

## Stage 9

| Area | Decision | Why |
|---|---|---|
| Physics | Our own, not SpriteKit's, which only draws | The same on every run, so the no-tunnelling and one-puck rules can be proven by tests |
| Start of a round | The puck rests against the centre line, on the side of the player who let in the last goal | The centre line is the gap between the phones, so the puck must start on one of them |
| Table | Each half is one and a half times as long as it is wide | Fits the smallest supported iPhone at full width |

## Stage 10

| Area | Decision | Why |
|---|---|---|
| Shape of a level | Fetch the other phone's key, come back through your gate, cross again and leave through the last gate | Always needs both keys and at least three crossings |
| Length | One level per match; "Play again" gives a new one | Same as the other games |
| Lost connection | The guest repeats which keys it has when it returns | The message about a key may be lost with the connection |
| Without a motion sensor | Drag to tilt | The simulator has no sensor |

## Stage 11

| Area | Decision | Why |
|---|---|---|
| Where a round runs | On the operator's phone, even when that phone did not host the session | The expert's phone must not hold the modules |
| What the expert sees | Only the manual: no timer, strikes or solved modules | Those depend on the modules, so talking has to tell them |
| Levels | 3, 4 and 6 modules; 3:00, 2:40 and 2:20; always 3 strikes | More modules, less time and longer lists each time |
| Tutorial | Every module once, with instructions, no time limit and no way to lose | Teaches the game without help from others |
| Two keys | Pressing too far apart is not a strike; the wrong key is | A slow connection should not cost a strike |
| Level | The player taps "Hold this angle" first. Holding a wrong angle for two seconds is a strike, and moving is not | Otherwise the operator could find the angle alone by trying them all |

## Stage 12

| Area | Decision | Why |
|---|---|---|
| Chess pieces | Original artwork in the style of chess.com, not a copy | Their pieces are copyrighted, and this repo is public |
| App icon | A play triangle across two halves, each in the other's colour | One game shared by two phones |
| Board colours | Blue squares with a warm highlight, as in the app icon | Asked for by the owner: our own colours, not those of chess.com |
| Air hockey | Both phones show the whole table | Asked for by the owner as "both players' views"; this is how we understood it |
| Hockey table | Each half is shorter than it is wide (0.84), and the puck is a little slower | Both halves must fit an iPhone SE at 92% of its width, and the puck now has less way to go |
| Boards and grids (S12-02) | Applies to what is played on. In Battleships, the player's own fleet is a smaller overview | Two full-width grids do not fit on one screen |
| Set level position | A button at the top right of the tilt maze | Leaves the space to the maze |
| Player name | Edited at the top of the home page, and the settings screen is gone | Asked for by the owner; the screen held nothing else |
| Chess premove | One move. A pawn that reaches the end becomes a queen | Asked for by the owner; there is no time to ask for the piece when it is played |
| Premove and draw offers | A planned move is dropped if the opponent has offered a draw | Moving declines the offer, which the player may not have seen |

## Stage 13

| Area | Decision | Why |
|---|---|---|
| Ball | Bounces once, on the receiver's half, also when serving | The real double bounce of a serve is hard to see from above |
| When to hit | Only after the bounce | As in table tennis, where a volley loses the point |
| Returns | Always land on the table. Aim depends on where the bat meets the ball and how it moves | Missing the table by accident is no fun without a real bat |
| Speed | From 1.05 to 2.6 screen widths a second, 0.06 more with every hit | To be judged on real iPhones (S13-08) |
| Serve | Swipe up through the resting ball. The bat must first be away from it | Otherwise a bat lying there would serve by accident |
| Points after a disconnect | Played again | As in air hockey: nobody can know where the ball was |
| Menu | Between air hockey and the tilt maze | Next to the game it is most like |
| Speed of a bat or paddle | That of the last 50 milliseconds, now also in air hockey | It was that of one short step, which made the same swipe soft or hard by chance |
| Ball on the hitter's screen | Slows down until it agrees with the other phone, and never jumps back | The other phone gets the ball a moment later |

## Stage 14

| Area | Decision | Why |
|---|---|---|
| Engine | Our own, written in Swift, about as strong as a good club player | Stockfish is a large C++ program under the GPL, and the spec allows no third-party packages |
| Its answers | A fixed number of positions per move instead of a fixed time | Both phones show the same review, and tests can rely on it |
| Labels | Book, brilliant, great, best, excellent, good, inaccuracy, mistake and blunder. No "miss" | chess.com does not publish exactly how it gives that one |
| Great and brilliant | From advantage thresholds alone, as asked for by the owner. We chose 20%, and that the move must not look best at first glance | Without the second rule, every time a player takes back a piece would count |
| Accuracy | The published formula of Lichess for each move, then the average | That of chess.com is secret, so the numbers will differ from theirs |
| Openings | About 50 well-known openings, written into the app | A small engine would call some of their moves inaccurate |
| Debug builds | The chess rules are always compiled with optimisation | Without it the engine is more than 50 times slower, and Xcode puts debug builds on phones |
| Looking back | A tap on the board returns to the game | Otherwise a player could try to move in an old position |
| New move while looking back | Returns to the game at once | The clock is running, so it must not be missed |
| Taken pieces | One neutral colour for both players | Black pieces cannot be seen on a dark background |
| Protocol version | Now 2, so both phones need this version | The guest now gets every move of a chess game |

## Stage 15

| Area | Decision | Why |
|---|---|---|
| Games | Eight. Tilt maze and Reactor stay for two people | Decided by the owner |
| Kind of AI | Written by hand for each game, on the phone | Works offline, is free and quick, and its strength can be measured |
| Levels | Easy, medium and hard, asked for at each start | The owner asked for it, and for no separate page |
| Results | Separate for each level, never mixed with those against people | Beating "easy" says nothing about "hard" |
| First move | Random, and then in turn, as with two phones | The same rules everywhere |
| Pace | The computer takes at least 0.7 seconds for a move, but a third of that in Scopa and to draw a domino | Otherwise its moves are hard to follow. The owner found Scopa too slow |
| Chess | Easy often misses things, medium looks two half-moves ahead, and hard uses the engine of the game review. Medium and hard know openings | A choice of real strengths, and games that differ |
| Draw offers in chess | The computer accepts when it is at least a pawn behind, or when nothing has been taken for a long time. It never offers one or resigns | Simple and predictable |
| Crazy Eights | Hard wins only about 54% against medium | The game is mostly luck. Trying out random endings was much slower and no better |
| Rematch | "Play again" stays at the same level | To change it, quit and tap the game again |
| Games on the home page | "Connect to play" only at Tilt Maze and Reactor, and nothing at the others | The owner asked for it |
| Validator | App tests run on two simulators at once | The same checks in less time |

## Stage 16

| Area | Decision | Why |
|---|---|---|
| Way to connect | Our own relay on Cloudflare instead of Game Center | Game Center needs a paid Apple account. The relay also fits how the app reconnects |
| Games | The six with turns | A delay can be felt in the real-time ones, and Reactor needs two people who hear each other |
| Codes | 12 characters without 0, O, 1 and I, sent by one player to the other | Six digits are enough in one room, but anyone on the internet could guess them |
| Encryption | Between the phones, with keys from the code | The relay does not have to be trusted with names and moves |
| Address of the relay | Only in `Config/Local.xcconfig` | The repository is public, and strangers could use up the owner's free plan |
| Limits of the relay | Two phones a room, and at most 300 KB a message | Nobody should use it for something else |
| Code after use | Works again for the same two players, to resume | As with the six digits nearby |
| Lost connection | Noticed after about 12 seconds online, 6 nearby | Mobile data often stops for a few seconds |
| Test of the real relay | A script of its own (`scripts/check-relay.sh`), next to the check that its rules match | The validator needs nothing but Xcode, and the relay needs Node.js |
| Network framework | Also for the relay (WebSocket) | The rule of no other networking code stays as it is |
| Hidden for now | The home page does not show "Play online". Everything behind it stays, and `showsOnline` in `AppModel` brings it back | The owner asked for it |

## Stage 17

| Area | Decision | Why |
|---|---|---|
| Bank | None. The two hands are compared directly | The owner asked for one against one |
| Turns | Both play at the same time, and see only the other one's first card | Whoever went second would know more. There is also less waiting |
| Points | First to 7. One a round, more for doubling and for a blackjack | No chips to count, which poker already has. Doubling keeps its risk |
| Splitting pairs, insurance | Left out | Insurance needs a bank, and two hands for each player do not fit well on the screen |
| Levels | Easy and medium make mistakes on purpose. Hard calculates its chances, and wins about 55% against medium | Even perfect play wins only about 52% against someone who stops at 17 |
| Place in the list | After poker | The card games stay together |

## Stage 18

| Area | Decision | Why |
|---|---|---|
| Rules | The common ones: 11 points, an equal card goes before a sum, and taking is compulsory. No variants such as scopa d'assi or napola | Known best, and easy to explain |
| Three or four kings on the table at the start | Dealt again | Nobody could clear the table. This is the usual rule |
| Primiera without all four suits | Not possible | The usual rule for two players |
| Cards | Own drawings in the manner of the cards from Naples, with a small number in the corner | The owner asked for cards closer to the real ones. No picture of a real deck is copied |
| Taken cards | Both see how many each player has taken, but not which | As with real cards, remembering them is part of the game |
| Playing a card | Tap it and what it takes. No questions, outlines or hints, and other taps do nothing | The owner asked for it |
| What the other player takes | Their card lies next to it for 0.6 seconds, before both go. It was 1.2 seconds until the owner found that too slow | There is no text about it any more, as the owner asked, and it would be easy to miss |
| Levels | Easy often plays anything, medium takes the most, hard also thinks of the answer and of the cards that are gone | Medium wins about 75% against easy, and hard about 68% against medium |
| Place in the list | After blackjack | The card games stay together |

## Stage 19

| Area | Decision | Why |
|---|---|---|
| Validator | `--games` runs every gate and the shared package tests, but leaves out the other games, and the UI tests of pairing, reconnecting and online play. It decides whether these stages are done | The owner asked not to test unchanged games again. The full command is still there |
| Order of the new games | Connect Four, Dots and Boxes, Dominoes, 8-ball pool | From the smallest to the largest |
| Discs | The host is red, the guest yellow | The best known colours |
| Playing a disc | One tap on the column, without confirming | Fast, and as in most apps. There is no undo in the other games either |
| Levels | Easy looks 2 moves ahead and sometimes plays anything, medium looks 4 ahead, hard as far as it can in 400,000 positions | Clearly different, and quick enough on a phone |
| Place in the list | After chess | The board games stay together |

## Stage 20

| Area | Decision | Why |
|---|---|---|
| Size | 5 by 5 boxes | Large enough for real tactics, and the lines are still easy to hit with a finger. An odd number leaves no draw |
| End | All lines are drawn, even once the winner is certain | How many boxes each has is part of the fun, and the last ones go quickly |
| Playing a line | One tap, without confirming | As in Connect Four |
| Levels | Easy misses about half of the boxes. Medium takes all it can and gives away as little as possible. Hard also leaves two boxes on purpose to win the next row, which is how good players win | Hard beats medium more than 80% of the time |
| Place in the list | After Connect Four | The board games stay together |

## Stage 21

| Area | Decision | Why |
|---|---|---|
| Kind of dominoes | The draw game, as it is the best known one for two | Block is shorter on choices, and All Fives needs more explaining |
| Points | First to 50, with the difference in pips | A match takes about ten minutes. The usual 100 would take twice as long |
| Start of a round | The players take turns, with any domino | Fair, and quicker to explain than the highest double |
| Playing | One tap, or two if it fits at both ends. No questions or hints | The owner asked for this in Scopa |
| Drawing | A button that only appears when nothing fits. The computer draws three times as fast as it plays | Nothing else is possible then, and it may have to draw many times |
| Levels | Easy plays anything that fits, medium the heaviest, hard tries out 40 ways in which the hidden dominoes could lie | Medium wins about 70% against easy, hard about 78% against medium |
| Place in the list | After Liar's Dice | Both are played with pips, before the card games |

## Stage 22

| Area | Decision | Why |
|---|---|---|
| Spin | None at first. Stage 23 added it | It needs one more control |
| Pockets | Not called before the shot | Simpler. Lucky shots count, as in most pubs |
| After a foul | The cue ball goes anywhere, also after the break | One rule for all fouls |
| 8 on the break | Comes back to its spot, and the match goes on | The usual rule |
| Balls and pockets | A little larger than on a real table | Easier to see and to hit on a phone |
| Who works out a shot | The host. The other phone repeats it only to show it, and then takes the host's positions | Tiny differences between phones can then never add up |
| While balls roll | Nobody can play, and the result waits | Otherwise the result would be known before the balls stop |
| Aiming line | Always shown, with a cross if the wrong ball would be hit first | Hard to judge on a small screen without it |
| With VoiceOver | Actions aim at one ball after the other, move the cue ball in steps and shoot softly or hard | Dragging needs eyes |
| The other player's aim | Not shown, only the shot | It would need many more messages |
| Levels | All aim for real shots, with less error at harder levels. Hard also plans the next shot | Medium wins more than 90% against easy, and so does hard against medium |
| Place in the list | After Dominoes, before the card games | Between the board games and the cards |

## Stage 23

| Area | Decision | Why |
|---|---|---|
| Control | A small ball above the power bar opens a large one over the table | A point on a ball as small as the one on the table cannot be set with a finger |
| Strength | A little more than on a real table | Otherwise it would hardly be seen on a phone |
| Left out | Side spin does not bend the way before a hit, or push the ball that is hit aside | Both are small on a real table, and the aiming line would no longer be right |
| Aiming line | Shows that the cue ball rolls on or comes back, but not where it stops | The rest is for the player to learn |
| Computer | Only hard uses top and back spin | Easy and medium stay as strong as they were |

## Stage 24

| Area | Decision | Why |
|---|---|---|
| Kind of game | Both play together, for points | With two players there are no teams to play against each other |
| Length | 8 rounds, 4 as the guide each | About ten minutes |
| Points to win | 18 of 32 | A little over 2 in each round. It can be changed after people have played it |
| Scales | 60 pairs written for this app | The cards of the board game belong to its publisher |
| Name | Wavelength, as the owner called it | It is also the name of the board game, so it should be changed before the app is offered to others |
| Clue | Spoken, never typed | Both are in the same room |
| Target | Never closer than 15 to an end | The whole target is always on the dial |

## Stage 25

| Area | Decision | Why |
|---|---|---|
| Layout | One column in the middle, also sideways | Every game keeps the order that players know from the phone |
| Size | The column is 0.7 times as wide as the window is high, and things grow up to twice | Leaves space above and below a board |
| Direction | Any on iPad, still only upright on iPhone | iPads are often used sideways, and the system asks for it |
| Turning while tilting | If the picture turns, Tilt Maze takes the new position as level, and Reactor stops holding the angle | The system does not let an app in a window stop it. The rotation lock in Control Centre does |
| After a match | The board keeps its size, and sideways the page can scroll behind the result | The board should not move, as on small iPhones |
| Pulse in Reactor | A lamp on iPads, as they cannot vibrate | Otherwise the module could only be solved with Show pattern |
| Texts | "Device" instead of "phone", also on iPhones | It is right for each pair of devices |

## Stage 26: A table for four, and Liar’s Dice

| Question | Decision | Why |
|---|---|---|
| How many? | Up to four in every game that allows more than two | Scopa, Dominoes and Pool end at four, and four names and hands still fit a phone |
| How do others join? | The code stays in the list of games until a match starts | Two players tap nothing extra |
| Who leaves? | The match ends and the rest stay together | In most games a hand or a turn order would be missing |
| Who is missing? | Everyone waits, and the host can go on without them | One empty battery should not end the evening for three |
| Games for another number of players | Not in the list | The owner wants nothing greyed out |
| Results with more than two | Not kept | "3 won, 1 lost" means nothing against several people |
| Computer players at a table | Not now | Not asked for, and everybody has a device |
| Protocol version | 3 | Older copies of the app do not know seats. All devices need this version |
| A match that was in progress before this update | In the games that now have room for more than two, except Crazy Eights and Liar’s Dice, it cannot be continued, and the app says so as for any save it cannot read. All others go on | Those saves now name their players. Reading the old form as well would need code in every game for a single update |
| Who comes too late? | They are told that there is no seat, except during Air Hockey and Ping Pong, when the host cannot be found until the match is over | Listening for others could make the movement stutter |

## Stage 27: Scopa for three and four

| Question | Decision | Why |
|---|---|---|
| Four players | Two pairs, partners opposite | The traditional way |
| Who is whose partner? | The order in which they joined | No extra screen. The host sees the order in the title and can have people join accordingly |
| Two share the most cards | No point for anybody | The same rule as with two |

## Stage 28: Crazy Eights for three and four

| Question | Decision | Why |
|---|---|---|
| How many cards each? | Five for three or four, and seven for two as before | The usual deal |
| Two have the fewest cards when everyone is stuck | They win together | Somebody else lost, so it is not a draw |

## Stage 29: Blackjack for three and four

| Question | Decision | Why |
|---|---|---|
| Is there a bank? | No, the best of all hands wins | The same game as with two |
| The best two hands are worth the same | Nobody gets points | The same rule as with two |
| Somebody else doubled | The winner gets that point too | Doubling stays a risk for whoever does it |

## Stage 30: Dominoes for three and four

| Question | Decision | Why |
|---|---|---|
| Four players | Two pairs, without a pile | The usual way to play with four |
| How many points win? | 100 for three or four, and 50 for two as before | A round is worth about twice as much |
| Somebody goes out, and their partner has many pips left | They do not count | Otherwise going out could lose the round |

## Stage 31: Poker for three and four

| Question | Decision | Why |
|---|---|---|
| Are folded cards shown at the end? | Yes, everyone’s | The owner asked for it with two |
| Somebody runs out of chips | They watch until the match ends | Buying in again would never end the match |
| Who gets an odd chip? | Whoever comes first after the button | The usual rule |

## Stage 32: Wavelength for three and four

| Question | Decision | Why |
|---|---|---|
| Who sets the needle? | The player after the guide, once all have talked | One needle that several move at once would be confusing |
| Do the others see it move? | No, only where it ends | They sit next to each other, and it keeps the links quiet |
| Three players | 9 rounds and 20 points | With 8 rounds, two would be the guide more often than the third |

## Stage 33: Dots and Boxes for three and four

| Question | Decision | Why |
|---|---|---|
| How large is the board? | 36 boxes for three or four | Everyone gets about as many as with two, and lines are still easy to hit on a small phone |
| Teams of two with four players? | No, everyone for themselves | The boxes are few enough for that |
| Two have the most boxes | They win together | 36 boxes can end level, and another game would take long |

## Stage 34: Pool, two against two

| Question | Decision | Why |
|---|---|---|
| Whose turn is it after a pair’s turn? | The next player at the table, who belongs to the other pair | Everyone plays, and nobody has to remember who shot last |
| Three players | Pool is not offered | There are only two groups of balls |
