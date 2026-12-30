#!/bin/bash
# Tests the real relay in relay/, which scripts/validate.sh cannot run because it needs Node.js.
#
#   scripts/check-relay.sh                  runs it on this Mac, without a Cloudflare account
#   scripts/check-relay.sh <name>           tests a deployed one, as in RELAY_HOST
#
# Uses the same tests as the relay inside the package tests.
set -euo pipefail
cd "$(dirname "$0")/.."

ADDRESS=${1:-}
if [ -z "$ADDRESS" ]; then
  PORT=8799
  ADDRESS=ws://127.0.0.1:$PORT
  mkdir -p .build
  export WRANGLER_SEND_METRICS=false
  (cd relay && exec npx --yes wrangler@4 dev --local --ip 127.0.0.1 --port "$PORT") > .build/relay.log 2>&1 &
  RELAY=$!
  # npx starts further programs, which have to stop too.
  trap 'pkill -P "$RELAY" 2>/dev/null || true; kill "$RELAY" 2>/dev/null || true' EXIT
  for _ in $(seq 60); do
    curl -s -o /dev/null "http://127.0.0.1:$PORT" && break
    sleep 1
  done
fi
PEERPLAY_RELAY=$ADDRESS swift test -c release -Xswiftc -enable-testing \
  --package-path Packages/PeerKit --scratch-path .build/packages/PeerKit --filter RelayTests
