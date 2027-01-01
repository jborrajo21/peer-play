#!/bin/bash
# Validates PeerPlay: quality gates, tests, coverage, and SPEC.md acceptance criteria.
#
#   scripts/validate.sh          everything (use this to decide whether a stage is done)
#   scripts/validate.sh --fast   skips the simulator build and the criteria check
#   scripts/validate.sh --games connectFour,scopa
#                                every gate and the shared package tests, but of the games' own
#                                tests only these, and of the shared screens only the home page,
#                                starting a game and the design (not pairing, reconnecting or
#                                online play). Checks only the current stage's criteria
#
# Exit codes:
#   0  all checks pass (and, without --fast, the current stage's [auto] criteria are met)
#   1  something is broken: fix it before doing anything else
#   2  nothing is broken, but acceptance criteria are still unmet: keep building
#
# Full logs are written to .build/validate/. Only needs Xcode; nothing to install.

set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

APP=PeerPlay
SERVICE=_duogames._tcp
STEP_TIMEOUT=2700 # seconds, so a deadlocked test cannot hang a loop
OUT=.build/validate
SPEC=SPEC.md

FAST=0
GAMES=   # as in Game.swift, separated by commas; empty for all
MODULES= # the same as Swift names, separated by |, such as ConnectFour|Scopa
OTHERS=  # matches the session tests of all other games
unset TEST_RUNNER_GAMES
module_of() { printf '%s%s' "$(cut -c1 <<< "$1" | tr '[:lower:]' '[:upper:]')" "$(cut -c2- <<< "$1")"; }
case "${1:-}" in
  "") ;;
  --fast) FAST=1 ;;
  --games)
    [ $# -eq 2 ] || { echo "Usage: $0 --games connectFour,scopa"; exit 1; }
    ALL_GAMES=$(perl -0ne 'print join "\n", $1 =~ /\w+/g if /^  case ([\w,\s]+?)\n\n/m' Packages/GameCore/Sources/GameCore/Game.swift)
    while IFS= read -r game; do
      module=$(module_of "$game")
      if ! grep -qxF -- "$game" <<< "$ALL_GAMES"; then
        echo "There is no game '$game'. There are: $(paste -sd ' ' - <<< "$ALL_GAMES")"
        exit 1
      elif [ ! -d "Packages/GameCore/Tests/${module}RulesTests" ] || [ ! -f "${APP}UITests/${module}UITests.swift" ] \
        || ! grep -rqE "struct ${module}Tests|func ${game}[A-Z(]" Packages/PeerKit/Tests; then
        echo "The game '$game' has no tests of its rules, over a link or of its screen."
        exit 1
      fi
      GAMES=${GAMES:+$GAMES,}$game
      MODULES=${MODULES:+$MODULES|}$module
    done < <(printf '%s\n' "$2" | tr ',' '\n')
    # Tests of the other games, by the names of their suites and functions.
    while IFS= read -r game; do
      grep -qxF -- "$game" <<< "$(tr ',' '\n' <<< "$GAMES")" \
        || OTHERS="${OTHERS:+$OTHERS|}$(module_of "$game")Tests/|[A-Za-z]+Tests/$game[A-Z(]"
    done <<< "$ALL_GAMES"
    ;;
  *) sed -n '2,18p' "$0"; exit 1 ;;
esac

rm -rf "$OUT"
mkdir -p "$OUT"
FAILED=0

pass() { printf '  ✓ %s\n' "$1"; }
# fail <message> [details]
fail() {
  FAILED=$((FAILED + 1))
  printf '  ✗ %s\n' "$1"
  if [ -n "${2:-}" ]; then printf '%s\n' "$2" | head -25 | cut -c1-240 | sed 's/^/      /'; fi
}
section() { printf '\n%s\n' "$1"; }
limited() { perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$STEP_TIMEOUT" "$@"; }
swift_files() { find "$@" -name .build -prune -o -name '*.swift' -print 2>/dev/null; }
# scan <extended regex> <paths...>: matches in Swift files, ignoring // comment lines
scan() {
  local pattern=$1
  shift
  swift_files "$@" | tr '\n' '\0' | xargs -0 grep -nHE -- "$pattern" 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'
}
# check_absent <description> <matches>
check_absent() { if [ -z "$2" ]; then pass "$1"; else fail "$1" "$2"; fi; }
# Compiler and test errors from a log, without terminal colours or link codes.
errors_in() {
  perl -pe 's/\e\]8;;[^\e]*\e\\//g; s/\e\[[0-9;]*m//g' "$1" \
    | grep -E '(error:|^✘|\*\* .* FAILED|failed \()' | grep -v '`- error:' | sort -u
}

SOURCES=()
for dir in "$APP" "${APP}Tests" "${APP}UITests" Packages; do
  [ -d "$dir" ] && SOURCES+=("$dir")
done

# ---------------------------------------------------------------- SPEC.md
section "Spec"
CRITERIA="$OUT/criteria.txt" # <stage> <id> <kind> <x|_>
STAGE=$(sed -nE 's/^Current stage: \*\*([0-9]+)\*\*.*/\1/p' "$SPEC" 2>/dev/null | head -1)
sed -nE 's/^- \[([ x])\] (S([0-9]+)-[0-9]{2}) \[(auto|gate|device)\] .*/\3 \2 \4 \1/p' "$SPEC" 2>/dev/null \
  | awk '{ print $1, $2, $3, ($4 == "x" ? "x" : "_") }' > "$CRITERIA"
MALFORMED=$(grep -nE '^- \[' "$SPEC" 2>/dev/null | grep -vE '^[0-9]+:- \[[ x]\] S[0-9]+-[0-9]{2} \[(auto|gate|device)\] ')
DUPLICATES=$(awk '{ print $2 }' "$CRITERIA" | sort | uniq -d)
if [ -z "$STAGE" ]; then
  fail "$SPEC has no 'Current stage: **N**' line"
elif ! grep -q "^$STAGE " "$CRITERIA"; then
  fail "$SPEC has no criteria for current stage $STAGE"
elif [ -n "$MALFORMED$DUPLICATES" ]; then
  fail "$SPEC has malformed or duplicate criteria" "$MALFORMED$DUPLICATES"
else
  pass "$SPEC parses; current stage is $STAGE"
fi

# ---------------------------------------------------------------- Quality gates
section "Quality gates"
for path in "$APP.xcodeproj" "$APP" "${APP}Tests" "${APP}UITests" \
  Packages/GameCore/Package.swift Packages/PeerKit/Package.swift; do
  [ -e "$path" ] || fail "missing $path (created in Stage 0)"
done

if [ ${#SOURCES[@]} -gt 0 ] && [ -n "$(swift_files "${SOURCES[@]}" | head -1)" ]; then
  if swift_files "${SOURCES[@]}" | tr '\n' '\0' \
    | xargs -0 xcrun swift-format lint --strict --parallel > "$OUT/format.log" 2>&1; then
    pass "swift-format is clean"
  else
    fail "swift-format (fix with: xcrun swift-format format -i -r <path>)" "$(cat "$OUT/format.log")"
  fi

  check_absent "no internet or deprecated networking APIs" \
    "$(scan 'URLSession|import (MultipeerConnectivity|WebKit|CFNetwork)' "${SOURCES[@]}")"
  check_absent "no third-party packages" \
    "$(scan '\.package\(url:' Packages; grep -n XCRemoteSwiftPackageReference "$APP.xcodeproj/project.pbxproj" 2>/dev/null)"
  check_absent "Network framework is used only in PeerKit" \
    "$(scan 'import (struct |class |enum |protocol |func )?Network([^A-Za-z]|$)' "${SOURCES[@]}" | grep -v '^Packages/PeerKit/')"
  check_absent "no disabled, skipped or known-failing tests" \
    "$(scan '\.disabled\(|XCTSkip|withKnownIssue|XCTExpectFailure' "${SOURCES[@]}" | grep -E '^[^:]*Tests/')"
fi

RULES=Packages/GameCore/Sources
if [ -d "$RULES" ]; then
  ALLOWED="Foundation|$(ls "$RULES" | paste -sd '|' -)"
  check_absent "rules import no UI, networking or device frameworks" \
    "$(scan '^[[:space:]]*(@[A-Za-z_]+(\([A-Za-z]+\))? +)*((public|package|internal|private|fileprivate) +)?import ' "$RULES" \
      | grep -vE "import +((struct|class|enum|protocol|func|let|var|typealias) +)?($ALLOWED)([.[:space:]]|\$)")"
  check_absent "rules use no unseeded randomness, hashValue or wall clock" \
    "$(scan 'SystemRandomNumberGenerator|\.hashValue|Hasher\(|arc4random|\.shuffled\(\)|\.shuffle\(\)|\.randomElement\(\)|\.random\(in: *[^,)]*\)|\.random\(\)|Date\(\)|Date\.now|ContinuousClock|SuspendingClock' "$RULES")"
fi

# ---------------------------------------------------------------- Packages
section "Packages (tests on macOS, release build)"
# test_package <name> <minimum line coverage %>
test_package() {
  local name=$1 minimum=$2 dir=Packages/$1 log=$OUT/$1.log scratch=.build/packages/$1
  [ -f "$dir/Package.swift" ] || return
  if ! grep -q 'treatAllWarnings(as: .error)' "$dir/Package.swift"; then
    fail "$name: Package.swift must set .treatAllWarnings(as: .error) on every target"
  fi
  local args=(-c release --package-path "$dir" --scratch-path "$scratch")
  local filter=() measured="/$dir/Sources/"
  if [ -n "$GAMES" ]; then
    if [ "$name" = GameCore ]; then
      filter=(--filter "^(GameCore|($MODULES)Rules)Tests\\.")
      measured="/$dir/Sources/($MODULES)Rules/"
    else
      filter=(--skip "^PeerKitTests\\.($OTHERS)")
      minimum=0 # Only some of the tests run, so their coverage says nothing.
    fi
  fi
  if ! limited swift test "${args[@]}" ${filter[@]+"${filter[@]}"} -Xswiftc -enable-testing \
    --enable-code-coverage > "$log" 2>&1; then
    local details
    details=$(errors_in "$log")
    fail "$name: tests (log: $log)" "${details:-$(tail -15 "$log")}"
    return
  fi
  local count
  count=$(grep -cE '^✔ Test [^r]|^Test Case .* passed' "$log")
  if [ "$count" -eq 0 ]; then
    fail "$name: no tests ran"
    return
  fi
  pass "$name: $count tests pass"
  [ "$minimum" -gt 0 ] || return

  local report percent
  report=$(swift test "${args[@]}" --show-codecov-path 2>/dev/null)
  percent=$(jq -r --arg dir "$measured" '
    [.data[0].files[] | select(.filename | test($dir)) | .summary.lines]
    | (map(.count) | add // 0) as $all
    | if $all == 0 then 0 else (map(.covered) | add) * 100 / $all | floor end' "$report" 2>/dev/null)
  if [ "${percent:-0}" -ge "$minimum" ]; then
    pass "$name: line coverage $percent% (minimum $minimum%)"
  else
    fail "$name: line coverage ${percent:-unknown}% is below $minimum%"
  fi
}
test_package GameCore 90
test_package PeerKit 80

# ---------------------------------------------------------------- App
if [ $FAST -eq 0 ] && [ -d "$APP.xcodeproj" ]; then
  section "App (iOS Simulator)"
  LOG=$OUT/app.log
  ONLY=(-skip-testing:"${APP}UITests/IPadUITests") # those run on iPads, below
  if [ -n "$GAMES" ]; then
    export TEST_RUNNER_GAMES=$GAMES
    ONLY=(-only-testing:"${APP}Tests" -only-testing:"${APP}UITests/MenuUITests"
      -only-testing:"${APP}UITests/SoloUITests/test_S15_07_everyGameStarts")
    for test in layout lightAndDark largestText; do
      for name in $(grep -oE "func test_[A-Za-z0-9_]*_$test\(" "${APP}UITests/DesignUITests.swift" | sed -E 's/func (.*)\(/\1/'); do
        ONLY+=(-only-testing:"${APP}UITests/DesignUITests/$name")
      done
    done
    for module in $(printf '%s' "$MODULES" | tr '|' ' '); do
      for file in "${APP}UITests/$module"*UITests.swift; do
        ONLY+=(-only-testing:"${APP}UITests/$(basename "$file" .swift)")
      done
    done
  fi
  # Newest installed iOS runtime, first iPhone in it.
  PLIST=.build/derived/Build/Products/Debug-iphonesimulator/$APP.app/Info.plist
  rm -f "$PLIST" # so a failed build cannot be judged by an old one
  SIMULATOR=$(xcrun simctl list devices available -j | jq -r '
    [.devices | to_entries[] | select(.key | test("iOS-"))
      | {version: (.key | split("iOS-")[1] | split("-") | map(tonumber)),
         phone: ([.value[] | select(.name | startswith("iPhone"))][0].udid)}
      | select(.phone)] | sort_by(.version) | last.phone // empty')
  STRICT=yes
  for target in "$APP" "${APP}Tests" "${APP}UITests"; do
    for configuration in Debug Release; do
      xcodebuild -project "$APP.xcodeproj" -target "$target" -configuration "$configuration" \
        -showBuildSettings 2>/dev/null | grep -q ' SWIFT_TREAT_WARNINGS_AS_ERRORS = YES' \
        || STRICT="$target $configuration"
    done
  done
  if [ "$STRICT" = yes ]; then
    pass "compiler warnings are errors in every target"
  else
    fail "SWIFT_TREAT_WARNINGS_AS_ERRORS must be YES in $STRICT"
  fi
  if [ -z "$SIMULATOR" ]; then
    fail "no iPhone simulator is installed (Xcode > Settings > Components)"
  elif limited xcodebuild test -project "$APP.xcodeproj" -scheme "$APP" \
    -destination "id=$SIMULATOR" -derivedDataPath .build/derived \
    -resultBundlePath "$OUT/app.xcresult" ${ONLY[@]+"${ONLY[@]}"} \
    -parallel-testing-enabled YES -parallel-testing-worker-count 2 \
    -test-timeouts-enabled YES -maximum-test-execution-time-allowance 300 > "$LOG" 2>&1; then
    xcrun xcresulttool get test-results tests --path "$OUT/app.xcresult" > "$OUT/app-tests.json" 2>/dev/null
    jq -r '.. | objects | select(.nodeType? == "Test Case" and .result == "Passed") | "app passed: \(.name)"' \
      "$OUT/app-tests.json" > "$OUT/app-passed.log" 2>/dev/null
    COUNT=$(grep -c '^app passed: ' "$OUT/app-passed.log")
    if [ "$COUNT" -gt 0 ]; then pass "app: builds, $COUNT tests pass"; else fail "app: no tests ran"; fi
  else
    DETAILS=$(errors_in "$LOG")
    fail "app: build or tests (log: $LOG)" "${DETAILS:-$(tail -15 "$LOG")}"
  fi

  # The smallest and largest iPhones and iPads that run the app, for the layout tests.
  # test_layout <device type> <tests...>: uses a simulator of its own, so that others stay as they are.
  test_layout() {
    local name="$APP layout $1" log="$OUT/layout-${1##*-}.log" type="com.apple.CoreSimulator.SimDeviceType.$1"
    local phone runtime test only=()
    for test in "${@:2}"; do only+=(-only-testing:"${APP}UITests/$test"); done
    runtime=$(xcrun simctl list runtimes available -j | jq -r '
      [.runtimes[] | select(.platform == "iOS")]
      | sort_by(.version | split(".") | map(tonumber)) | last.identifier // empty')
    phone=$(xcrun simctl list devices available -j \
      | jq -r --arg name "$name" --arg runtime "$runtime" \
        '[.devices[$runtime][]? | select(.name == $name)][0].udid // empty')
    [ -n "$phone" ] || phone=$(xcrun simctl create "$name" "$type" "$runtime" 2> "$log")
    if [ -z "$phone" ]; then
      fail "layout: cannot create a simulator of $1" "$(cat "$log")"
      return
    fi
    run_layout() {
      rm -rf "$OUT/layout-${1##*-}.xcresult"
      # Right after its start, a simulator is too busy to open the tests.
      limited xcrun simctl bootstatus "$phone" -b > /dev/null 2>&1
      limited xcodebuild test-without-building -project "$APP.xcodeproj" -scheme "$APP" \
        -destination "id=$phone" -derivedDataPath .build/derived -parallel-testing-enabled NO \
        -resultBundlePath "$OUT/layout-${1##*-}.xcresult" \
        "${only[@]}" > "$log" 2>&1 \
        && grep -qE "^Test Case .* passed" "$log"
    }
    # Once more, but only if no test has even started.
    if run_layout "$1" || { ! grep -qE "^Test Case .* started" "$log" \
      && grep -q "failed to launch" "$log" && run_layout "$1"; }; then
      pass "layout is right on $1"
    else
      fail "layout on $1 (log: $log)" "$(errors_in "$log")"
    fi
    [ -z "$phone" ] || xcrun simctl shutdown "$phone" > /dev/null 2>&1
  }
  if [ "${STAGE:-0}" -ge 12 ] && [ $FAILED -eq 0 ]; then
    # One after the other: two simulators that start at once are too slow for UI tests.
    test_layout iPhone-SE-3rd-generation DesignUITests/test_S12_01_S12_02_S12_04_layout TablesUITests
    test_layout iPhone-17-Pro-Max DesignUITests/test_S12_01_S12_02_S12_04_layout
  fi
  if [ "${STAGE:-0}" -ge 25 ] && [ $FAILED -eq 0 ]; then
    test_layout iPad-mini-A17-Pro IPadUITests PairingUITests ReactorUITests TablesUITests
    test_layout iPad-Pro-13-inch-M5-12GB IPadUITests
  fi

  check_absent "no build system warnings" "$(grep -hE '^warning: |: warning: ' "$LOG" 2>/dev/null | sort -u)"

  if [ -f "$PLIST" ]; then
    if plutil -extract NSLocalNetworkUsageDescription raw "$PLIST" > /dev/null 2>&1 \
      && plutil -extract NSBonjourServices json -o - "$PLIST" 2>/dev/null | grep -q "\"$SERVICE\""; then
      pass "Info.plist declares local network use and $SERVICE"
    else
      fail "Info.plist needs NSLocalNetworkUsageDescription and NSBonjourServices containing $SERVICE"
    fi
  fi
fi

# ---------------------------------------------------------------- Criteria
if [ $FAST -eq 1 ]; then
  section "Result"
  if [ $FAILED -gt 0 ]; then
    echo "  BROKEN: $FAILED check(s) failed."
    exit 1
  fi
  echo "  Fast checks pass. App tests and acceptance criteria were NOT checked."
  exit 0
fi

# An [auto] criterion is met when a test with its ID in the name PASSED in this run:
#   @Test("S3-02: ...")  or  func test_S3_02_...()
if [ -n "$GAMES" ]; then
  section "Acceptance criteria of stage ${STAGE:-?} (only $GAMES was tested)"
else
  section "Acceptance criteria up to stage ${STAGE:-?}"
fi
UNMET=0
PENDING_DEVICE=0
PASSED_IDS=$(cat "$OUT"/*.log 2>/dev/null \
  | grep -E '^✔ Test |^Test Case .* passed|^app passed: ' \
  | grep -oE 'S[0-9]+[-_][0-9]{2}' | tr '_' '-' | sort -u)
while read -r stage id kind ticked; do
  [ "$stage" -le "${STAGE:--1}" ] || continue
  text=$(grep -E "^- \[[ x]\] $id " "$SPEC" | sed -E 's/^- \[[ x]\] //' | cut -c1-110)
  # Earlier stages passed when they were finished. Here, their tests did not run.
  if [ "$kind" = auto ] && { [ -z "$GAMES" ] || [ "$stage" -eq "$STAGE" ]; } && ! grep -qx "$id" <<< "$PASSED_IDS"; then
    UNMET=$((UNMET + 1))
    echo "  ○ no passing test: $text"
  elif [ "$stage" -lt "$STAGE" ] && [ "$kind" != device ] && [ "$ticked" != x ]; then
    UNMET=$((UNMET + 1))
    echo "  ○ unticked in an earlier stage: $text"
  elif [ "$kind" = device ] && [ "$ticked" != x ]; then
    PENDING_DEVICE=$((PENDING_DEVICE + 1))
    echo "  ☐ needs a person with two iPhones: $text"
  fi
done < "$CRITERIA"
[ -n "$STAGE" ] && [ $UNMET -eq 0 ] && pass "every [auto] criterion${GAMES:+ of stage $STAGE} has a passing test"

section "Result"
if [ $FAILED -gt 0 ]; then
  echo "  BROKEN: $FAILED check(s) failed."
  exit 1
elif [ $UNMET -gt 0 ]; then
  echo "  INCOMPLETE: nothing is broken; $UNMET criteria unmet."
  exit 2
elif [ $PENDING_DEVICE -gt 0 ]; then
  echo "  STAGE $STAGE AUTOMATED PART DONE. $PENDING_DEVICE device check(s) still need a person."
else
  echo "  STAGE $STAGE DONE."
fi
exit 0
